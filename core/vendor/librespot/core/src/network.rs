//! Spotifast: the phone's network changed, or a connection stopped answering.
//!
//! A phone that moves between Wi-Fi and cellular keeps its old connections,
//! but nothing ever comes over them again, and nothing says so. Requests on
//! them waited for minutes. Here the app says when the network changed.

use std::sync::{
    LazyLock,
    atomic::{AtomicU64, Ordering},
};

use tokio::sync::watch;

static CHANGES: LazyLock<watch::Sender<u64>> = LazyLock::new(|| watch::channel(0).0);
static CONNECTIONS: AtomicU64 = AtomicU64::new(0);

/// The phone is on another network: requests under way start again over it.
pub fn changed() {
    drop_connections();
    CHANGES.send_modify(|n| *n += 1);
}

/// Resolves its `changed()` at the next network change.
pub fn watch() -> watch::Receiver<u64> {
    CHANGES.subscribe()
}

/// The next request opens a new connection instead of using a waiting one.
pub fn drop_connections() {
    CONNECTIONS.fetch_add(1, Ordering::AcqRel);
}

pub(crate) fn connections() -> u64 {
    CONNECTIONS.load(Ordering::Acquire)
}
