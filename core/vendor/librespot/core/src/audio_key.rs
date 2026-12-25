use std::{
    collections::{HashMap, VecDeque},
    future::Future,
    io::Write,
    sync::{Arc, LazyLock},
    time::Duration,
};

use byteorder::{BigEndian, ByteOrder, WriteBytesExt};
use bytes::Bytes;
use thiserror::Error;
use tokio::{
    sync::{Mutex, oneshot},
    time::Instant,
};

use crate::{Error, FileId, SpotifyId, packet::PacketType, util::SeqGenerator};

#[derive(Debug, Hash, PartialEq, Eq, Copy, Clone)]
pub struct AudioKey(pub [u8; 16]);

#[derive(Debug, Error)]
pub enum AudioKeyError {
    #[error("audio key error {0}")]
    AesKey(u16),
    #[error("other end of channel disconnected")]
    Channel,
    #[error("unexpected packet type {0}")]
    Packet(u8),
    #[error("sequence {0} not pending")]
    Sequence(u32),
    #[error("audio key response timeout")]
    Timeout,
    #[error("audio key requests are backing off after a refusal")]
    BackingOff,
}

impl From<AudioKeyError> for Error {
    fn from(err: AudioKeyError) -> Self {
        match err {
            AudioKeyError::AesKey(_) => Error::unavailable(err),
            AudioKeyError::Channel => Error::aborted(err),
            AudioKeyError::Sequence(_) => Error::aborted(err),
            AudioKeyError::Packet(_) => Error::unimplemented(err),
            AudioKeyError::Timeout => Error::aborted(err),
            AudioKeyError::BackingOff => Error::resource_exhausted(err),
        }
    }
}

component! {
    AudioKeyManager : AudioKeyManagerInner {
        sequence: SeqGenerator<u32> = SeqGenerator::new(0),
        pending: HashMap<u32, (FileId, oneshot::Sender<Result<AudioKey, Error>>)> = HashMap::new(),
        // Spotifast: one for every connection, so that a new connection doesn't
        // forget that Spotify just asked for a pause.
        pacer: Arc<KeyPacer> = PACER.clone(),
    }
}

static PACER: LazyLock<Arc<KeyPacer>> = LazyLock::new(Arc::default);

/// Spotifast: the keys Spotify gave since the app was opened, so that going back
/// to a song, or signing in again under it, doesn't ask a second time. In
/// memory only, by account.
static GIVEN: LazyLock<std::sync::Mutex<Given>> = LazyLock::new(Default::default);

#[derive(Default)]
struct Given {
    account: String,
    keys: HashMap<FileId, AudioKey>,
}

impl Given {
    const MOST: usize = 500;

    fn get(&self, account: &str, file: FileId) -> Option<AudioKey> {
        (self.account == account)
            .then(|| self.keys.get(&file).copied())
            .flatten()
    }

    fn keep(&mut self, account: &str, file: FileId, key: AudioKey) {
        if self.account != account || self.keys.len() >= Self::MOST {
            self.keys.clear();
            self.account = account.to_string();
        }
        self.keys.insert(file, key);
    }
}

impl AudioKeyManager {
    pub(crate) fn dispatch(&self, cmd: PacketType, mut data: Bytes) -> Result<(), Error> {
        let seq = BigEndian::read_u32(data.split_to(4).as_ref());

        let (file, sender) = self
            .lock(|inner| inner.pending.remove(&seq))
            .ok_or(AudioKeyError::Sequence(seq))?;

        match cmd {
            PacketType::AesKey => {
                let mut key = [0u8; 16];
                key.copy_from_slice(data.as_ref());
                if let Ok(mut given) = GIVEN.lock() {
                    given.keep(&self.session().username(), file, AudioKey(key));
                }
                // Skipped meanwhile: the answer still counts.
                if sender.send(Ok(AudioKey(key))).is_err() {
                    self.pacer().answered(true);
                }
            }
            PacketType::AesKeyError => {
                error!(
                    "error audio key {:x} {:x}",
                    data.as_ref()[0],
                    data.as_ref()[1]
                );
                let code = BigEndian::read_u16(data.as_ref());
                self.pacer().refused_with(code);
                if sender.send(Err(AudioKeyError::AesKey(code).into())).is_err() {
                    self.pacer().answered(false);
                }
            }
            _ => {
                trace!("Did not expect {cmd:?} AES key packet with data {data:#?}");
                return Err(AudioKeyError::Packet(cmd as u8).into());
            }
        }

        Ok(())
    }

    /// Requests the audio key of `file`.
    ///
    /// Requests go out one at a time, at least 200 ms apart. When Spotify
    /// refuses a key, the session waits 3, then 5, then 10 seconds before it
    /// asks for any key again, and this key is asked for again after each
    /// wait, up to seven times, before the refusal is returned. A key that
    /// arrives ends the wait.
    pub async fn request(&self, track: SpotifyId, file: FileId) -> Result<AudioKey, Error> {
        if let Some(key) = self.given(file) {
            return Ok(key);
        }
        let pacer = self.pacer();
        // Skipped past in this moment, this load is dropped and asks nothing.
        tokio::time::sleep(pacer.settle()).await;
        pacer.request(|| self.request_now(track, file)).await
    }

    /// Requests the audio key of `file` once, for a caller that can do
    /// without it, such as one fetching ahead of time. It waits its turn
    /// like [`request`](Self::request), but while the session is waiting
    /// after a refusal it fails at once with [`AudioKeyError::BackingOff`]
    /// instead of asking, and a refusal is returned without asking again.
    pub async fn try_request(&self, track: SpotifyId, file: FileId) -> Result<AudioKey, Error> {
        if let Some(key) = self.given(file) {
            return Ok(key);
        }
        let pacer = self.pacer();
        pacer.ask(false, || self.request_now(track, file)).await
    }

    /// Whether the session is waiting after a refused key before it asks
    /// for another.
    pub fn is_backing_off(&self) -> bool {
        self.pacer().is_backing_off()
    }

    fn given(&self, file: FileId) -> Option<AudioKey> {
        GIVEN.lock().ok()?.get(&self.session().username(), file)
    }

    fn pacer(&self) -> Arc<KeyPacer> {
        self.lock(|inner| inner.pacer.clone())
    }

    async fn request_now(&self, track: SpotifyId, file: FileId) -> Result<AudioKey, Error> {
        let (tx, rx) = oneshot::channel();

        let seq = self.lock(move |inner| {
            let seq = inner.sequence.get();
            inner.pending.insert(seq, (file, tx));
            seq
        });

        self.send_key_request(seq, track, file)?;
        const KEY_RESPONSE_TIMEOUT: Duration = Duration::from_millis(1500);
        match tokio::time::timeout(KEY_RESPONSE_TIMEOUT, rx).await {
            Err(_) => {
                error!("Audio key response timeout");
                Err(AudioKeyError::Timeout.into())
            }
            Ok(k) => k?,
        }
    }

    fn send_key_request(&self, seq: u32, track: SpotifyId, file: FileId) -> Result<(), Error> {
        let mut data: Vec<u8> = Vec::new();
        data.write_all(&file.0)?;
        data.write_all(&track.to_raw())?;
        data.write_u32::<BigEndian>(seq)?;
        data.write_u16::<BigEndian>(0x0000)?;

        self.session().send_packet(PacketType::RequestKey, data)
    }
}

/// The shortest time between two audio key requests.
const MIN_REQUEST_GAP: Duration = Duration::from_millis(200);

/// How long the session waits before asking for a key after one, two, and
/// three or more refusals in a row. Spotify does not say that it limits how
/// fast keys may be asked for, but refusals come in bursts that asking again
/// at once prolongs, and that stop after a few seconds of quiet (see
/// librespot-org/librespot#1649).
const REFUSAL_BACKOFF: [Duration; 3] = [
    Duration::from_secs(3),
    Duration::from_secs(5),
    Duration::from_secs(10),
];

/// How many times [`AudioKeyManager::request`] asks again for a refused key,
/// each time after the back-off: at about 3, 8, 18, 28, 38, 48 and 58 s.
/// Refusals for asking too fast (code 2) were measured to last 28 to 40 s
/// (librespot-org/librespot#1844), and three times gave up just before the end.
const REFUSAL_RETRIES: usize = 7;

/// As many for other codes, seen where an account gets no keys at all.
const OTHER_RETRIES: usize = 3;

/// Spotifast: songs asked for within [`QUICK`] of each other are being skipped
/// through. The first asks for its key at once; each one after it waits this
/// long first, so that only the song that is stayed on asks. Its download
/// starts meanwhile.
const SETTLE: [Duration; 4] = [
    Duration::ZERO,
    Duration::from_millis(300),
    Duration::from_millis(500),
    Duration::from_millis(800),
];
const QUICK: Duration = Duration::from_millis(1500);

/// Asking again takes a moment, in which the back-off isn't over yet.
const ASKING_AGAIN: Duration = Duration::from_secs(3);

/// Paces the audio key requests of a session.
#[derive(Default)]
struct KeyPacer {
    /// Held for the whole of a request, so only one is in flight. It keeps
    /// when the last one was sent.
    turn: Mutex<Option<Instant>>,
    backoff: std::sync::Mutex<Backoff>,
    /// When a song last asked, and how many did in quick succession.
    quick: std::sync::Mutex<(Option<Instant>, usize)>,
    tally: std::sync::Mutex<Tally>,
}

#[derive(Default)]
struct Backoff {
    /// Refusals in a row, since the last key that arrived.
    refusals: usize,
    /// No key is asked for before this.
    until: Option<Instant>,
}

fn is_refusal(error: &Error) -> bool {
    matches!(
        error.error.downcast_ref::<AudioKeyError>(),
        Some(AudioKeyError::AesKey(_))
    )
}

fn retries_for(error: &Error) -> usize {
    match error.error.downcast_ref::<AudioKeyError>() {
        Some(AudioKeyError::AesKey(2)) => REFUSAL_RETRIES,
        _ => OTHER_RETRIES,
    }
}

/// Spotifast: how often keys were asked for and refused lately, for the log.
#[derive(Default)]
struct Tally {
    asked: VecDeque<Instant>,
    refused: VecDeque<Instant>,
    code: u16,
}

const TALLY: Duration = Duration::from_secs(300);

impl Tally {
    fn add(times: &mut VecDeque<Instant>) {
        let now = Instant::now();
        while times.front().is_some_and(|at| now - *at > TALLY) || times.len() >= 1000 {
            times.pop_front();
        }
        times.push_back(now);
    }

    fn words(&self) -> String {
        let now = Instant::now();
        let lately = |times: &VecDeque<Instant>| times.iter().filter(|at| now - **at <= TALLY).count();
        let (asked, refused) = (lately(&self.asked), lately(&self.refused));
        if refused == 0 {
            format!("{asked} keys in 5 min")
        } else {
            format!("{asked} keys in 5 min, {refused} refused with {}", self.code)
        }
    }
}

/// "12 keys in 5 min, 3 refused with 2".
pub fn key_tally() -> String {
    PACER.tally.lock().map(|t| t.words()).unwrap_or_default()
}

impl KeyPacer {
    fn refused_with(&self, code: u16) {
        if let Ok(mut tally) = self.tally.lock() {
            tally.code = code;
        }
    }

    fn backoff(&self) -> std::sync::MutexGuard<'_, Backoff> {
        self.backoff
            .lock()
            .expect("audio key back-off mutex should not be poisoned")
    }

    fn backoff_until(&self) -> Option<Instant> {
        self.backoff().until.filter(|until| *until > Instant::now())
    }

    fn is_backing_off(&self) -> bool {
        self.backoff()
            .until
            .is_some_and(|until| until + ASKING_AGAIN > Instant::now())
    }

    /// How long a song asking now should wait first.
    fn settle(&self) -> Duration {
        let mut quick = self.quick.lock().expect("quick mutex should not be poisoned");
        let now = Instant::now();
        let again = quick.0.is_some_and(|last| now - last < QUICK);
        *quick = (Some(now), if again { quick.1 + 1 } else { 0 });
        SETTLE[quick.1.min(SETTLE.len() - 1)]
    }

    /// Spotify's answer: a key ends the back-off, a refusal starts or lengthens it.
    fn answered(&self, given: bool) {
        if !given {
            if let Ok(mut tally) = self.tally.lock() {
                Tally::add(&mut tally.refused);
            }
        }
        let mut backoff = self.backoff();
        if given {
            *backoff = Backoff::default();
            return;
        }
        backoff.refusals += 1;
        let delay = REFUSAL_BACKOFF[backoff.refusals.min(REFUSAL_BACKOFF.len()) - 1];
        warn!("Spotify refused an audio key, waiting {delay:?} before asking for another");
        backoff.until = Some(Instant::now() + delay);
    }

    /// Asks with `ask` until a refusal has been asked again
    /// [`REFUSAL_RETRIES`] times.
    async fn request<F, Fut>(&self, mut ask: F) -> Result<AudioKey, Error>
    where
        F: FnMut() -> Fut,
        Fut: Future<Output = Result<AudioKey, Error>>,
    {
        let mut retries = 0;
        loop {
            match self.ask(true, &mut ask).await {
                Err(e) if is_refusal(&e) && retries < retries_for(&e) => {
                    retries += 1;
                    debug!("Asking again for a refused audio key ({retries})");
                }
                result => return result,
            }
        }
    }

    /// Asks once with `ask` when it is this request's turn. While the
    /// session backs off, it waits for the end if `wait`, and otherwise
    /// fails without asking.
    async fn ask<F, Fut>(&self, wait: bool, ask: F) -> Result<AudioKey, Error>
    where
        F: FnOnce() -> Fut,
        Fut: Future<Output = Result<AudioKey, Error>>,
    {
        let mut last_sent = self.turn.lock().await;

        if let Some(until) = self.backoff_until() {
            if !wait {
                return Err(AudioKeyError::BackingOff.into());
            }
            tokio::time::sleep_until(until).await;
        }
        if let Some(last_sent) = *last_sent {
            tokio::time::sleep_until(last_sent + MIN_REQUEST_GAP).await;
        }

        *last_sent = Some(Instant::now());
        if let Ok(mut tally) = self.tally.lock() {
            Tally::add(&mut tally.asked);
        }
        let result = ask().await;

        match &result {
            Ok(_) => self.answered(true),
            Err(e) if is_refusal(e) => self.answered(false),
            // A timeout or a lost connection says nothing about whether
            // Spotify would give the key.
            Err(_) => {}
        }

        result
    }
}

#[cfg(test)]
mod tests {
    use std::sync::{
        Mutex as StdMutex,
        atomic::{AtomicUsize, Ordering},
    };

    use super::*;

    const KEY: AudioKey = AudioKey([7; 16]);

    /// A key server that answers each request in turn from `answers`,
    /// refusing once they run out, and notes when each request came.
    struct KeyServer {
        answers: StdMutex<Vec<bool>>,
        asked_at: StdMutex<Vec<Instant>>,
        start: Instant,
        in_flight: AtomicUsize,
        most_in_flight: AtomicUsize,
    }

    impl KeyServer {
        fn new(answers: &[bool]) -> Arc<Self> {
            Arc::new(Self {
                answers: StdMutex::new(answers.iter().rev().copied().collect()),
                asked_at: StdMutex::default(),
                start: Instant::now(),
                in_flight: AtomicUsize::new(0),
                most_in_flight: AtomicUsize::new(0),
            })
        }

        async fn ask(self: Arc<Self>) -> Result<AudioKey, Error> {
            self.asked_at.lock().unwrap().push(Instant::now());
            let in_flight = self.in_flight.fetch_add(1, Ordering::SeqCst) + 1;
            self.most_in_flight.fetch_max(in_flight, Ordering::SeqCst);
            // The answer takes a moment to arrive.
            tokio::time::sleep(Duration::from_millis(50)).await;
            self.in_flight.fetch_sub(1, Ordering::SeqCst);
            if self.answers.lock().unwrap().pop().unwrap_or(false) {
                Ok(KEY)
            } else {
                Err(AudioKeyError::AesKey(2).into())
            }
        }

        /// When each request came, in milliseconds since the server started.
        fn asked_at_ms(&self) -> Vec<u128> {
            self.asked_at
                .lock()
                .unwrap()
                .iter()
                .map(|at| (*at - self.start).as_millis())
                .collect()
        }
    }

    #[tokio::test(start_paused = true)]
    async fn requests_go_out_one_at_a_time_and_spaced() {
        let pacer = Arc::new(KeyPacer::default());
        let server = KeyServer::new(&[true; 4]);

        let requests = (0..4).map(|_| {
            let pacer = pacer.clone();
            let server = server.clone();
            async move { pacer.request(|| server.clone().ask()).await }
        });
        let results = futures_util::future::join_all(requests).await;

        assert!(results.iter().all(|key| matches!(key, Ok(KEY))));
        assert_eq!(server.most_in_flight.load(Ordering::SeqCst), 1);
        // Each waits for the previous answer (50 ms) and then for the gap
        // since it was sent.
        assert_eq!(server.asked_at_ms(), vec![0, 200, 400, 600]);
    }

    #[tokio::test(start_paused = true)]
    async fn a_refused_key_is_asked_again_after_a_growing_back_off() {
        let pacer = KeyPacer::default();
        let server = KeyServer::new(&[false, false, false, true]);

        let key = pacer.request(|| server.clone().ask()).await;

        assert!(matches!(key, Ok(KEY)));
        // Refused at 50, 3050 + 50 and 8100 + 50 ms: 3, 5 and 10 s back-offs.
        assert_eq!(server.asked_at_ms(), vec![0, 3050, 8100, 18150]);
        assert!(!pacer.is_backing_off());
    }

    #[tokio::test(start_paused = true)]
    async fn a_key_refused_through_every_retry_is_reported() {
        let pacer = KeyPacer::default();
        let server = KeyServer::new(&[]);

        let key = pacer.request(|| server.clone().ask()).await;

        assert!(key.as_ref().is_err_and(is_refusal));
        assert_eq!(server.asked_at_ms().len(), REFUSAL_RETRIES + 1);
        assert!(pacer.is_backing_off());

        // The back-off stays at its longest until a key arrives.
        let start = Instant::now();
        let _ = pacer.ask(true, || server.clone().ask()).await;
        assert_eq!(
            server.asked_at.lock().unwrap().last().unwrap(),
            &(start + REFUSAL_BACKOFF[2])
        );
    }

    #[tokio::test(start_paused = true)]
    async fn a_refusal_holds_back_every_request_of_the_session() {
        let pacer = Arc::new(KeyPacer::default());
        let server = KeyServer::new(&[false, true, true]);

        let first = pacer.ask(true, || server.clone().ask()).await;
        assert!(first.as_ref().is_err_and(is_refusal));
        assert!(pacer.is_backing_off());

        // Another track's key waits for the back-off too.
        let second = pacer.request(|| server.clone().ask()).await;
        assert!(matches!(second, Ok(KEY)));
        assert_eq!(server.asked_at_ms(), vec![0, 3050]);

        // A key that arrives ends the back-off, so the next request only
        // keeps the gap.
        assert!(!pacer.is_backing_off());
        let third = pacer.request(|| server.clone().ask()).await;
        assert!(matches!(third, Ok(KEY)));
        assert_eq!(server.asked_at_ms(), vec![0, 3050, 3250]);
    }

    #[tokio::test(start_paused = true)]
    async fn an_optional_request_is_not_sent_during_a_back_off() {
        let pacer = KeyPacer::default();
        let server = KeyServer::new(&[false, true]);

        let _ = pacer.ask(true, || server.clone().ask()).await;
        let optional = pacer.ask(false, || server.clone().ask()).await;

        assert!(matches!(
            optional
                .as_ref()
                .map_err(|e| e.error.downcast_ref::<AudioKeyError>()),
            Err(Some(AudioKeyError::BackingOff))
        ));
        assert_eq!(server.asked_at_ms(), vec![0]);

        tokio::time::advance(REFUSAL_BACKOFF[0]).await;
        let optional = pacer.ask(false, || server.clone().ask()).await;
        assert!(matches!(optional, Ok(KEY)));
    }

    /// Seven skips, 0.6 s apart, each dropping the load before it, as the player does.
    #[tokio::test(start_paused = true)]
    async fn skipping_fast_asks_for_the_first_and_the_last_only() {
        let pacer = KeyPacer::default();
        let server = KeyServer::new(&[true; 7]);
        let ask = || async {
            tokio::time::sleep(pacer.settle()).await;
            pacer.request(|| server.clone().ask()).await
        };
        for _ in 0..6 {
            let _ = tokio::time::timeout(Duration::from_millis(250), ask()).await;
            tokio::time::sleep(Duration::from_millis(350)).await;
        }
        assert!(ask().await.is_ok());
        assert_eq!(server.asked_at_ms().len(), 2);

        // Later on, a single skip waits for nothing.
        tokio::time::sleep(QUICK).await;
        assert_eq!(pacer.settle(), Duration::ZERO);
    }

    #[tokio::test(start_paused = true)]
    async fn an_answer_for_a_skipped_song_still_counts() {
        let pacer = KeyPacer::default();
        pacer.answered(false);
        assert!(pacer.is_backing_off());
        let optional = pacer.ask(false, || async { Ok(KEY) }).await;
        assert!(optional.is_err());
        pacer.answered(true);
        assert!(!pacer.is_backing_off());
    }

    #[tokio::test(start_paused = true)]
    async fn asking_again_still_counts_as_holding_back() {
        let pacer = KeyPacer::default();
        pacer.answered(false);
        tokio::time::advance(REFUSAL_BACKOFF[0] + Duration::from_millis(100)).await;
        assert!(pacer.is_backing_off());
        assert!(pacer.ask(false, || async { Ok(KEY) }).await.is_ok());
    }

    #[test]
    fn a_given_key_is_kept_for_its_account_only() {
        let mut given = Given::default();
        let file = FileId([1; 20]);
        given.keep("one", file, KEY);
        assert_eq!(given.get("one", file), Some(KEY));
        assert_eq!(given.get("two", file), None);
        given.keep("two", FileId([2; 20]), KEY);
        assert_eq!(given.get("one", file), None);
        for n in 0..=Given::MOST {
            let mut id = [0; 20];
            id[..8].copy_from_slice(&(n as u64).to_be_bytes());
            given.keep("two", FileId(id), KEY);
        }
        assert!(given.keys.len() <= Given::MOST);
    }

    /// What was measured: every key refused for 28 s after the first refusal.
    #[tokio::test(start_paused = true)]
    async fn a_song_outlasts_the_whole_hold() {
        let pacer = KeyPacer::default();
        let start = Instant::now();
        let key = pacer
            .request(|| async move {
                if start.elapsed() < Duration::from_secs(28) {
                    Err(AudioKeyError::AesKey(2).into())
                } else {
                    Ok(KEY)
                }
            })
            .await;
        assert!(matches!(key, Ok(KEY)));
        assert!(start.elapsed() < Duration::from_secs(30));
        pacer.refused_with(2);
        assert_eq!(
            pacer.tally.lock().unwrap().words(),
            "5 keys in 5 min, 4 refused with 2"
        );
        tokio::time::advance(TALLY + Duration::from_secs(1)).await;
        assert_eq!(pacer.tally.lock().unwrap().words(), "0 keys in 5 min");
    }

    /// An account that gets no keys at all isn't made to wait a minute a song.
    #[tokio::test(start_paused = true)]
    async fn another_refusal_is_given_up_sooner() {
        let pacer = KeyPacer::default();
        let start = Instant::now();
        let key = pacer
            .request(|| async { Err(AudioKeyError::AesKey(1).into()) })
            .await;
        assert!(key.is_err());
        assert!(start.elapsed() < Duration::from_secs(20));
    }

    #[tokio::test(start_paused = true)]
    async fn a_timeout_does_not_start_a_back_off() {
        let pacer = KeyPacer::default();

        let timeout = pacer
            .ask(true, || async { Err(AudioKeyError::Timeout.into()) })
            .await;

        assert!(timeout.is_err());
        assert!(!pacer.is_backing_off());
    }
}
