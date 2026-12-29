# MediaRemote Adapter

Upstream: https://github.com/ungive/mediaremote-adapter

Pinned commit: `0e82bf1c44ec39554fbfc402ec88a48c6ae2a0fd`.

The included adapter sources, public headers and Perl launcher are unmodified and licensed under the adjacent BSD 3-Clause LICENSE. Dyno builds an arm64 framework locally; builds do not download executable code or dependencies. The upstream test client is not shipped or invoked.

This adapter uses Apple's private MediaRemote framework through the system Perl executable. It is not an Apple-supported API or a guarantee of App Store eligibility, future OS compatibility, or support for media that does not publish to system Now Playing. It does not install a browser add-on, request Accessibility/Screen Recording access, modify browser security settings, or capture system audio. Dyno requests metadata without artwork and does not persist it.
