# Native Intel-only mapping guard signed artifact review

The exact source guard patch `0075-server-native-intel-mapping-only.patch` SHA256 `d158c46df32282edde645f8e99f1593b7ce8f017e5d296a3e295d0df3c2359e0` follows 0048/0061. The ordinary Intel mapping behavior remains; Apple Silicon/Rosetta or unproven systems keep Wine's regular section/backing behavior. No hybrid mapping server, experimental lifecycle or installer is included.

Original full 45-object unsigned Intel guard server SHA256 `ea55fff85c4279adc1d1da613f6acb58e848daf3bfd01da584afbc374d81f7b3`. Apple `/usr/bin/strip -S -o STRIPPED ORIGINAL` produces exact `ce96d621a1768ae26a758a04f7e5805064c0eead8b7b1068dcfcd5d607a04826`. `tools/release-verification/verify-intel-only-debug-strip.py ORIGINAL STRIPPED` checks 10 exact runtime code/data sections and all mapped segment payloads, chained fixups/exports/function starts/data-in-code, 2864 non-debug symbols and 302 indirect symbols unchanged, removing 9825 debug STABS only. No private absolute path token remains in the derivative. Ordinary existing maintainer signing with the exact official loader and fresh-inode `tools/build-signed-app.sh` produced:

- Signed server SHA256 `36c8fcbf2c65b7aff803310568c02d46d849467f951eddc1da68b77657b53644`.
- Signed embedded loader SHA256 `1f372b14c07b78e26b36a25e1d74f585860d6de59ead79e49290dd51d1ed000c`.
- App archive SHA256 `b3630434284b01cc5f815be572e8343968a3018afe5a19b6d1173567f6d4114d`.
- Exact normal original designated identifier and certificate requirement, original app launcher/plist bytes unchanged, module server equals embedded server. `verify-normal-signing.py` proves 10 unsigned-to-signed server and 12 previous-to-new signed loader sections byte-identical and unchanged non-signature load/segment/linkedit payloads. All other RC3 module hashes preserved, no private path token in newly signed server. Fresh separate scratch assembly verified all 4919 runtime and 10 app manifest entries; only server/signed-server link and expected app signatures/loader changed.

The platform decision mock tests and actual native Intel detection passed. Separate normally signed actual scratch fixture checks for Intel and translated Apple Silicon remain release prerequisites. Do not alter a working installed setup merely from the binary proof. No production installation or publication was performed by this build review.
