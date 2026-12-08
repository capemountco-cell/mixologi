# Mixology

blank page

This project was built with [Lovable](https://lovable.dev).

**Live app**: https://mixologi.lovable.app

## Build with Lovable

Continue developing this project in the [Lovable editor](https://lovable.dev/projects/359e18cc-12b7-4ee6-86df-7407304d1d65).

- **Ship faster**: describe what you want to build and Lovable handles the code.
- **Stay in sync**: every change made in Lovable is committed straight to this repository.
- **Full ownership**: this code is yours. Push to `main` on GitHub and your changes sync back into Lovable, ready for your next prompt.

## Development

Prefer working locally? You need Node.js and npm — [install with nvm](https://github.com/nvm-sh/nvm#installing-and-updating).

```sh
git clone <this-repository-url>
cd <repository-name>
npm i
npm run dev
```

## Mixology iOS bar coach

The native iPhone app lives in [`ios/`](ios/) (SwiftUI, iOS 17+, project generated with XcodeGen from `ios/project.yml`).
GitHub Actions (`.github/workflows/ios.yml`) runs the unit tests and builds an unsigned `Mixology.ipa` artifact for sideloading.

- Real-time feedback for bartenders: free-pour accuracy (ml vs target), shake and stir technique, and step-by-step drink builds.
- Technique analysis runs on-device with Apple Vision body- and hand-pose detection (no video leaves the phone).
- The coach "Hope" speaks with ElevenLabs (voice `WAhoMTNdLdMoq1j3wf3I`); adaptive lines and AI recipes are written by OpenAI.
- Both keys stay server-side in the Supabase edge function [`backend/mixology-api`](backend/mixology-api/index.ts)
  (project `fillsign`), which also backs up session scores to `public.mixology_sessions`.
