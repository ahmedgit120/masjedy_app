/// Phase 7 recitation licensing gate (2026-12-23).
///
/// Research outcome: no reviewed source clearly permits optional
/// per-surah streaming/download inside Masjedy's constraints
/// (no server, no paid/keyed APIs, no bundled audio) with a
/// primary-source license we can rely on. See
/// docs/phase7-recitation-licensing-decision.md for the evidence
/// per source (Islamic Network, EveryAyah, MP3Quran,
/// Quran Foundation) and the decision options for Ahmed.
///
/// Therefore recitation audio ships DISABLED: this file is the
/// single gate. It intentionally contains no audio URLs, no
/// reciter catalogue, and no network code, so nothing can stream,
/// download, or cache audio until Ahmed approves a licensed
/// source and a future phase replaces this gate with a real
/// download manager + player (with attribution and
/// delete-my-data coverage) under that license.
enum RecitationAvailability {
  /// Blocked until a clearly licensed source is approved.
  disabledLicensing,
}

abstract final class RecitationGate {
  static const RecitationAvailability availability =
      RecitationAvailability.disabledLicensing;

  /// True only when a licensed source is approved and implemented.
  static bool get isEnabled =>
      availability != RecitationAvailability.disabledLicensing;

  /// No audio is bundled, streamed, downloaded, or cached.
  static const bool hasBundledAudio = false;
  static const bool hasNetworkAudio = false;
}
