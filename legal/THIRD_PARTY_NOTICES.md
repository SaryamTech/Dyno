# Dyno Third-Party Notices

Document version: 2026-12-30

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

## Weather and place data

Weather data from MET Norway (Norwegian Meteorological Institute): https://www.met.no/en

Forecast service: Locationforecast compact API, https://api.met.no/weatherapi/locationforecast/2.0/compact

Data license: Creative Commons Attribution 4.0 International (CC BY 4.0): https://creativecommons.org/licenses/by/4.0/

Provider license and attribution information: https://api.met.no/doc/License

API service terms and privacy information: https://api.met.no/doc/TermsOfService

CC BY 4.0 permits commercial use with attribution. Dyno credits MET Norway in the Weather screen and links the license. Dyno selects and formats forecast responses, converts units, maps condition symbols and groups available forecast samples into daily temperature ranges; these are Dyno's transformations, and ranges may cover partial days. Unavailable feels-like temperatures and precipitation probabilities are omitted rather than invented; available precipitation amounts retain their forecast period. Dyno draws its own condition illustrations and does not use Yr icons. It does not claim to originate the forecasts, and no provider endorsement is implied.

The data license is separate from API service conditions. MET Norway's limit is 20 requests per second per application across all installations; agreement with MET Norway is required before exceeding it. Dyno sends forecasts directly without a Saryam weather server or API key, identifies the app and public support contact in its User-Agent, truncates queried coordinates to four decimals and maintains a local HTTP cache with expiry, conditional revalidation and retry backoff. See the Privacy Notice for direct request disclosures and provider logs stored in Oslo.

Apple MapKit provides place search. Apple's CLGeocoder reverse-geocoding service resolves a selected place's time zone when missing. These Apple services are subject to Apple's applicable platform/service terms and privacy policy, rather than the MET Norway data license.

## Exchange rates

Source: European Central Bank (ECB), euro foreign exchange reference rates: https://www.ecb.europa.eu/stats/policy_and_exchange_rates/euro_reference_exchange_rates/html/index.en.html

Rates between two currencies other than the euro are calculated by Dyno from the ECB's figures. The rates are published for information purposes only, and the ECB discourages using them for transactions. No endorsement by the ECB is implied.

## Apple platform components and third-party names

Dyno uses macOS frameworks, system fonts and SF Symbols under applicable Apple platform terms. Apple, macOS, Safari and their marks belong to Apple. Browser, media-service, calendar-provider and reference-product names remain their owners' marks and are used descriptively. Alcove and Flow are independent products; their source, logos and assets are not distributed with Dyno. Anthropic, Claude and OpenAI are named only to describe compatibility and services you can connect. The original Dyno dinosaur drawing is not taken from a browser's dinosaur artwork.
