# MyHarur wordmark and opening sequence

The wordmark uses Lato Black Italic, with MyHarur's navy-to-blue gradient.
Source: https://github.com/google/fonts/tree/main/ofl/lato
The typeface license is saved alongside the source font and in the bundled
brand assets. The full font stays in design/fonts; it is not shipped in the APK.

Run python tools/generate_wordmark.py to regenerate the wordmark, seven ordered
Flutter letter outlines, Android launcher icons and web branding assets.
The default generate_brand_assets.py command delegates to that generator;
the former image-import pipeline requires the explicit --legacy-import flag.

The opening sequence writes and fills each letter from left to right, displays
one name, and opens the app directly. There is no second developer-credit page.
It is skippable, plays once per launch, and respects reduced-motion settings.

Google and email are the primary login choices. Phone and username/password
are under Other sign-in methods. Browse as guest is a small secondary link.
The original MyHarur Auth project currently issues eight-digit email OTPs;
SMS and authenticator codes remain six digits. No provider or quota was changed.
