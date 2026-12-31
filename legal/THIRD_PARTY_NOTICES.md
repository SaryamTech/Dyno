# Dyno Third-Party Notices

Document version: 2026-12-31

Dyno is published by Saryam Engineering Private Limited ("Saryam"), India. Contact: support@saryam.com. Registered address: Industrial Plot No. 11, Area III, Nagavalli Amman Koil Street, Maraimalai Nagar, Chengalpattu, Tamil Nadu 603209, India. GSTIN: 33AAPCS9068L1ZJ.

## MediaRemote Adapter

Source: https://github.com/ungive/mediaremote-adapter

Pinned source commit: 0e82bf1c44ec39554fbfc402ec88a48c6ae2a0fd. The adapter sources, headers and Perl launcher are built/bundled locally. The complete license is reproduced below and also shipped beside the helper. Dyno's build omits the upstream test client. The adapter uses Apple's private MediaRemote framework through the system Perl executable; this is not an Apple-supported API, an endorsement, or an App Store eligibility claim.

BSD 3-Clause License

Copyright (c) 2025, Jonas van den Berg and contributors

Redistribution and use in source and binary forms, with or without modification, are permitted provided that the following conditions are met:

1. Redistributions of source code must retain the above copyright notice, this list of conditions and the following disclaimer.

2. Redistributions in binary form must reproduce the above copyright notice, this list of conditions and the following disclaimer in the documentation and/or other materials provided with the distribution.

3. Neither the name of the copyright holder nor the names of its contributors may be used to endorse or promote products derived from this software without specific prior written permission.

THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS "AS IS" AND ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT LIMITED TO, THE IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS FOR A PARTICULAR PURPOSE ARE DISCLAIMED. IN NO EVENT SHALL THE COPYRIGHT HOLDER OR CONTRIBUTORS BE LIABLE FOR ANY DIRECT, INDIRECT, INCIDENTAL, SPECIAL, EXEMPLARY, OR CONSEQUENTIAL DAMAGES (INCLUDING, BUT NOT LIMITED TO, PROCUREMENT OF SUBSTITUTE GOODS OR SERVICES; LOSS OF USE, DATA, OR PROFITS; OR BUSINESS INTERRUPTION) HOWEVER CAUSED AND ON ANY THEORY OF LIABILITY, WHETHER IN CONTRACT, STRICT LIABILITY, OR TORT (INCLUDING NEGLIGENCE OR OTHERWISE) ARISING IN ANY WAY OUT OF THE USE OF THIS SOFTWARE, EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE.

## Exchange rates

Source: European Central Bank (ECB), euro foreign exchange reference rates: https://www.ecb.europa.eu/stats/policy_and_exchange_rates/euro_reference_exchange_rates/html/index.en.html

Rates between two currencies other than the euro are calculated by Dyno from the ECB's figures. The rates are published for information purposes only, and the ECB discourages using them for transactions. No endorsement by the ECB is implied.

## Apple platform components and third-party names

Dyno uses macOS frameworks (including SwiftUI, AppKit, PDFKit, ImageIO, CoreImage, Vision, QuickLookUI, AVFoundation, CoreAudio, EventKit, and CryptoKit), system fonts and SF Symbols under applicable Apple platform terms. Apple, macOS, and their marks belong to Apple. Media-service, calendar-provider and reference-product names remain their owners' marks and are used descriptively. Alcove and Flow are independent products; their source, logos and assets are not distributed with Dyno. Anthropic, Claude, OpenAI, and Model Context Protocol (MCP) are named only to describe compatibility and local integrations you can connect. The original Dyno dinosaur drawing is not taken from a browser's dinosaur artwork.
