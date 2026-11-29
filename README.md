# ruby-dcp

A Ruby library for reading Digital Cinema Packages (DCPs).
Extract compositions, assets, and playback ranges for your own cinema server or inspection tools.

```ruby
require 'dcp'

package = DCP.open('/path/to/dcp', verify: true)
composition = package.compositions.first
puts composition.title
puts composition.duration_seconds  # Rational, without rounding errors

package.playback_plan(composition.id).each do |segment|
  puts segment.timeline_start
  puts segment.duration_seconds
  puts segment.picture.path
  puts segment.picture.start_seconds
  puts segment.sound&.path
end
```

You can also use `require 'ruby-dcp'`.

## Installation

Requires Ruby 3.1 or later. Uses REXML, OpenSSL, and Base64.
Install directly from GitHub:

```ruby
# Your application's Gemfile
gem 'ruby-dcp', github: 'se4weed/ruby-dcp', branch: 'main'
```

For development or building the gem:

```sh
git clone https://github.com/se4weed/ruby-dcp.git
cd ruby-dcp
```

Install dependencies, run the tests, and build the gem:

```sh
bundle install
bundle exec rake test
mkdir -p pkg
gem build ruby-dcp.gemspec --output pkg/ruby-dcp-0.1.0.gem
```

## Supported features

- SMPTE and Interop ASSETMAP, PKL, and CPL documents. Standard namespaces are checked rather than treating arbitrary XML as DCP metadata.
- Resolution of ASSETMAP asset IDs to files, including URL-escaped relative paths.
- Verification of PKL sizes, SHA-1/SHA-256 hashes, and ASSETMAP chunk lengths.
- Size and hash verification against every PKL when an asset is shared across multiple PKLs. Public asset metadata attributes return values from the first PKL.
- MainPicture, MainSound, MainSubtitle, and MainClosedCaption references and playback ranges.
- Multiple reels and timing calculations from EntryPoint, Duration, and EditRate. Times are expressed as `Rational` values in seconds.
- Preservation of MainMarkers and CompositionMetadataAsset in `reel.metadata_xml`, without interpreting marker semantics.
- Public SMPTE KDM metadata, RSA-OAEP/SHA-1 decryption, and content key extraction.

The initial release supports a single directory and volume, with one chunk per asset and a zero offset.
Split assets, references to other packages (VF/OV composition), 3D, and auxiliary media raise explicit errors.
Subtitle support covers references and playback ranges only; subtitles are not rendered.

**This is not a video playback library.** Reading and decrypting media within MXF files, JPEG 2000 decoding, XYZ color conversion, audio output, AV synchronization, and display belong to the media backend.
This library supplies that backend with file paths, playback ranges, and the keys associated with assets.

## Inspecting a package

```ruby
package = DCP.open('/path/to/dcp')
package.standard                 # :smpte / :interop
package.assets                   # Hash keyed by UUID
package.asset('urn:uuid:…').path  # Bare UUIDs also work; supply a valid UUID
package.compositions             # One Composition per CPL
package.composition('…')         # Select by CPL ID

package.validate!                # File existence, CPL references, and timelines
package.verify!                  # Also PKL sizes/hashes and ASSETMAP lengths
```

`DCP.open` alone can read metadata even when media files are missing.
`playback_plan`, `validate!`, and `verify!` reject missing assets.
For packages with multiple CPLs, pass an explicit CPL ID to `playback_plan`.
`verify!` hashes each complete media file incrementally without loading it all into RAM.
It does not verify XML signatures, certificate trust, or the correctness of media inside MXF files.

### Playback ranges

```ruby
track = composition.reels.first.picture
track.asset_id
track.edit_rate        # For example, Rational(24, 1)
track.intrinsic_duration
track.entry_point      # In edit units
track.duration         # In edit units
track.start_seconds    # entry_point / edit_rate
track.duration_seconds
track.encrypted?
track.key_id
```

`segment.timeline_start` is the start position in the overall presentation, while `segment.picture.start_seconds` is the start position within the asset.
Pass these distinct positions to your backend accordingly.
Reels with mismatched picture and sound durations, and ranges extending beyond an asset's duration, are rejected.

## Extracting content keys from a KDM

```ruby
kdm = DCP::KDM.open('/path/to/kdm.xml')
kdm.title
kdm.cpl_id
kdm.recipient_subject
kdm.recipient_issuer
kdm.recipient_serial
kdm.not_before
kdm.not_after
kdm.active_at?(Time.now) # Time comparison only; not playback authorization

keys = kdm.decrypt(private_key: File.binread('/path/to/private.pem'))
keys.each do |key|
  puts key.id
  puts key.type
  # key.bytes contains binary AES key data. Pass it to the backend; do not log it.
end

composition = package.compositions.first
content_keys = keys.for_composition(composition) # { key_id => AES key bytes }
```

A KDM alone is not enough to extract keys. You need the private key matching its recipient.
`private_key:` accepts a PEM string or an `OpenSSL::PKey::RSA` object. Use `password:` for an encrypted PEM.
The CPL ID, key IDs, key types, and validity period are checked for consistency between the public metadata and decrypted content.
The legacy 134-byte Interop format and other encryption schemes are currently unsupported.
Key objects omit AES key data from `inspect`. The values returned by `bytes` and `for_composition` are secret.

**KDM XML signature and certificate chain verification are not implemented.** `signature_verified?` always returns `false`.
Consistency between public metadata and decrypted content does not authenticate the issuer.
Cryptographic decryption is possible outside the validity period. `active_at?` only checks that the time is at or after the start and before the end; it does not implement DCI operational requirements such as expiry during a presentation.
This functionality is not intended for commercial playback authorization or use as a DCI-compliant Security Manager.

## CLI

```sh
bundle exec dcp-info --verify /path/to/dcp
# From an uninstalled working tree
ruby -Ilib exe/dcp-info --verify /path/to/dcp
```

Outputs JSON containing compositions, each reel's presentation start time, and asset paths and ranges.
Times are exact rational numbers represented as strings, such as `"1/1"`.
`checksum_verified` indicates file integrity verification only.

## Tests and reference samples

```sh
bundle exec rake test
```

The regular tests use independently generated metadata, dummy assets, and encrypted blocks, without network access.
Dummy assets are not valid MXF files or playable video.

Integration tests using real files are also available:

```sh
ruby examples/fetch_reference.rb
bundle exec rake test
ruby -Ilib examples/inspect.rb tmp/reference/smpte
ruby -Ilib exe/dcp-info --verify tmp/reference/interop
```

The script downloads real SMPTE and Interop DCPs, public test KDMs, and test private keys (NOT_FOR_PRODUCTION) from a [pinned libdcp commit](https://github.com/cth103/libdcp/tree/277f5ff221b073a88111013612d6441928924cbc), verifying their Git blob hashes.
The real DCPs are one-second test packages containing picture and sound. Tests check file references, timing, and hashes; they do not play the video or audio.
Extracted KDM keys are compared with the expected values in upstream `kdm_test.cc`.
Three integration tests are skipped until the fixtures have been downloaded. After downloading, they run without network access.

External data and its GPL license are saved under `tmp/reference`.
External data and private keys are excluded from the gem distribution. This independently written library is licensed under MIT.

## Main exceptions

- `DCP::InvalidXML`: Invalid XML or required fields.
- `DCP::InvalidPackage`: Invalid references, ranges, or package structure.
- `DCP::UnsupportedFormat`: Unsupported namespaces, asset formats, chunk layouts, or other features.
- `DCP::MissingAsset`: Missing files, assets, or content keys.
- `DCP::IntegrityError`: Size or checksum mismatch.
- `DCP::DecryptionError`: KDM decryption failure or a mismatch between public metadata and decrypted content.

Path traversal and symbolic links leading outside the package, as well as XML DTDs, are rejected.
All library exceptions inherit from `DCP::Error`. Depending on the API, OS-level file read errors may also propagate as `SystemCallError`.

## Next integration step

Connect a backend that consumes this library's `playback_plan`, accesses MXF media, and outputs video and audio to move toward playback in Ruby Cinema.
