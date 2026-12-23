//! Spotifast: silence as long as a song, for a player nobody hears.

use super::{AudioDecoder, AudioPacket, AudioPacketPosition, DecoderError, DecoderResult};
use crate::{NUM_CHANNELS, SAMPLE_RATE};

/// Short enough that a pause or a seek is followed at once.
const PACKET_MS: u32 = 50;

pub struct SilentDecoder {
    position_ms: u32,
    duration_ms: u32,
}

impl SilentDecoder {
    pub fn new(duration_ms: u32) -> Self {
        Self { position_ms: 0, duration_ms }
    }
}

impl AudioDecoder for SilentDecoder {
    fn seek(&mut self, position_ms: u32) -> Result<u32, DecoderError> {
        self.position_ms = position_ms.min(self.duration_ms);
        Ok(self.position_ms)
    }

    fn next_packet(&mut self) -> DecoderResult<Option<(AudioPacketPosition, AudioPacket)>> {
        if self.position_ms >= self.duration_ms {
            return Ok(None);
        }
        let position = AudioPacketPosition { position_ms: self.position_ms, skipped: false };
        self.position_ms += PACKET_MS;
        let samples = (SAMPLE_RATE * PACKET_MS / 1000) as usize * usize::from(NUM_CHANNELS);
        Ok(Some((position, AudioPacket::Samples(vec![0.0; samples]))))
    }
}
