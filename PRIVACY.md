# Privacy Policy for Kurn

**Last updated: December 31, 2026**

Kurn is a local-first app. This policy describes, plainly, what that means in
practice — grounded in what the app's code actually does, not aspirational
language. Kurn's iOS Privacy Manifest (`PrivacyInfo.xcprivacy`) declares no
tracking and no collected data types, and this document explains the substance
behind that declaration.

## What Kurn stores

When you record a meeting, Kurn stores the following **on your device**:

- Audio recordings (`.m4a` files)
- Transcripts, speaker labels, and AI-generated summaries
- Meeting titles, notes, tags, folders, and your organization of them
- Any semantic search index or chat history you generate while using the app
- Photos and PDFs you attach, generated documents, and — if you turn it on —
  the Knowledge facts compiled from your transcripts
- Your glossary of names and terms, if you keep one

This data lives in the app's local SwiftData store, a protected directory under
the app's Documents folder and a protected glossary file, encrypted at rest by
iOS Data Protection. By default, opening the parts of the app that show
recordings requires Face ID, Touch ID, or your device passcode — you can turn
that requirement off in Settings, but the on-disk encryption stays on
regardless.

Kurn does not operate a server. There is no backend that receives, stores, or
processes your meetings. Nothing you record is uploaded anywhere unless you
explicitly turn on one of the optional cloud features described below.

### Device backups

If you back up your device with iCloud Backup or to a computer, that backup
includes Kurn's recordings, transcripts, summaries and other content, as it does
for any app. Kurn does not start or read these backups; you control them in iOS
Settings. To leave your meetings out of new backups, turn off **Include meetings
in backups** in Settings → Privacy & Cloud; they then cannot be restored if the
device is lost. Downloaded models, enhanced listening copies and Kurn's own
safety copies are always left out.

Who can open a backup depends on how you make it, not on the encryption on your
device. iCloud backups are encrypted, but Apple holds the keys unless you turn on
Advanced Data Protection. A computer backup is protected by a password only if
you choose to encrypt it. API keys are stored so that they cannot be restored to
another device.

## What Kurn does not collect

Kurn has no analytics SDK, no crash-reporting service, no advertising
identifiers, and no user accounts. Nothing about how you use the app is
collected, aggregated, or sent to the developer. This is declared formally in
the app's Privacy Manifest, which lists zero collected data types.

## When data leaves your device

Meeting content leaves your device only through a feature you turn on or an
action you take. Cloud AI features are off until you choose a cloud provider.
They send data **directly from your device** to the provider you configure,
using an API key you supply and that Kurn stores in the iOS Keychain (never in
plain app storage, never transmitted to the Kurn developer), and only after you
grant that provider permission. Settings → Privacy & Cloud lists the
permissions and lets you remove them.

- **Cloud transcription** — an OpenAI-compatible Whisper API (OpenAI, Groq, or
  a custom compatible endpoint you enter yourself) or ElevenLabs. Sends audio.
- **Cloud AI text features** — OpenAI, Anthropic, Google Gemini, Groq, or a
  custom OpenAI-compatible endpoint. Summaries, translation, chat and documents,
  automatic titles, tag suggestions, transcript correction and Knowledge send
  meeting text, which can include the text of photos and PDFs you attached and
  material derived from other meetings (for chat, and for names Knowledge
  already knows). Transcript correction also sends your glossary's terms. A
  batch of older meetings you confirmed for Knowledge can keep running while the
  app is in the background.
- **Cloud read aloud** — if you pick a cloud voice, the text being read is sent
  to that provider. The default voice is on your device.

In all cases the request goes straight from your device to the provider using
your own credentials — Kurn's developer is not a party to that request and never
sees the content. That provider's own privacy policy and terms govern how they
handle what you send them.

Other network and Apple services, none of which carries recordings or
transcripts:

- **Template sync** (off by default) copies your own summary templates to your
  iCloud key-value storage.
- **Model downloads** you approve fetch files from their publishers.
- While a cloud summary or chat provider is in use, the app checks this
  repository's public list of model limits and prices at most once a day, with a
  request that carries no key or content.

Exporting, sharing or copying a meeting sends it wherever you choose. If you
never enable or use any of these, none of your meeting content leaves your
device, except in a [device backup](#device-backups) you have turned on.

## Diagnostics

Settings includes an opt-in toggle for on-device crash/hang reports (built on
Apple's MetricKit) and a log viewer/exporter. Both stay on-device and are only
shared if you explicitly export and send them yourself — for example,
attaching an exported log to a bug report. Nothing diagnostic is transmitted
automatically. Simple in-app usage counters (e.g., for onboarding prompts)
never leave the device at all.

## Your controls

- Delete an individual recording or meeting at any time from within the app.
- Delete all data from Settings, which removes every recording, transcript, and
  summary, and your glossary, from the device. Your settings are kept, and so
  are your API keys unless you choose to delete them too. Backups you already
  made are not changed.
- Turn the Face ID / Touch ID / passcode gate on or off in Settings.
- Turn diagnostic reports on or off in Settings, and delete previously saved
  reports from the diagnostics screen.
- Remove a configured AI provider's API key from the Keychain at any time from
  Settings. iOS can keep these keys after you remove the app; if you install Kurn
  again, it deletes them the first time it opens.

## Children's privacy

Kurn does not collect data of any kind, from any user, so there is no
age-related data collection to describe. The app is not directed at children.

## Open source

Kurn's full source code, including every file referenced in this policy, is
public. You can verify any claim made here directly:
<https://github.com/carlosmazzei/Kurn>.

## Changes to this policy

Changes to this policy are made through the same public GitHub repository as
the app's source code, so its history is visible in the repository's commit
log.

## Contact

Questions about this policy or the app's data handling can be raised as a
GitHub issue at <https://github.com/carlosmazzei/Kurn/issues>, or by emailing
carlos.mazzei@gmail.com.
