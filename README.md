# picoruby-msgpack

MessagePack for PicoRuby, mruby and mruby/c, written in pure Ruby.

## Usage

```ruby
require 'msgpack'   # PicoRuby only

bytes = MessagePack.pack({ "temp" => 21.5, "ids" => [1, 2, 3] })
MessagePack.unpack(bytes)   # => {"temp" => 21.5, "ids" => [1, 2, 3]}
```

`MessagePack.pack` and `MessagePack.unpack` are the whole API. For UTF-8
Strings and the other types below, they produce and read the same bytes as the
CRuby `msgpack` gem. Every String is packed as str; the CRuby gem packs binary
(ASCII-8BIT) Strings as bin instead.

## Installation

PicoRuby (mruby and mruby/c VMs) and mruby, in the build configuration, pinned
to a commit of this repository:

```ruby
conf.gem github: 'minishibakobo/picoruby-msgpack', checksum_hash: '<commit>'
```

mruby/c, which has no gem system: compile `mrblib/msgpack.rb` together with
the application, library first.

```sh
mrbc -o app.mrb picoruby-msgpack/mrblib/msgpack.rb app.rb
```

## Types

| Ruby | packed as | unpacked from |
|---|---|---|
| `nil`, `true`, `false` | nil, bool | nil, bool |
| Integer | the narrowest int / uint | any int / uint |
| Float | float64 | float32, float64 |
| String | str | str, bin |
| Symbol | str | — |
| Array | array | array |
| Hash | map | map |

Unpacking returns map keys as they are on the wire, so Symbol keys come back
as Strings.

Errors:

- `MessagePack::MalformedFormatError` (a `MessagePack::UnpackError`): truncated
  data, an invalid byte, or bytes left after the object.
- `MessagePack::UnknownExtTypeError` (a `MessagePack::UnpackError`): an ext type.
- `RangeError`: unpacking an integer that the VM's Integer cannot hold, or
  packing an Integer outside both the int64 and the uint64 range. On the mruby
  VM with `mruby-bigint`, such an integer unpacks as a Bignum instead.
- `TypeError`: packing any other class.

## Limits on mruby/c

- A String longer than 65535 bytes (including the String `pack` returns), an
  Array with more than 65535 elements, or a Hash with more than 32767 pairs
  cannot be packed or unpacked.
- On R2P2's mruby/c firmware for Pico 2 W, a subnormal Float packs as zero.

## Development

Requirements: git, a C compiler, make, the CRuby in `.ruby-version`, and, for the
32-bit VM, Linux on x86_64 with gcc-multilib. On another machine that VM is built
and run in a Linux container with Docker.

```sh
bundle install
rake test                                            # every check
bundle exec ruby test/run_all.rb picoruby mrubyc64   # the ones named
rake lint                                            # RuboCop's Lint on the code CRuby runs
```

[picorake](https://github.com/minishibakobo/picorake) runs the same tasks. The
versions of mruby, mruby/c and PicoRuby are in `test/run_all.rb`. The checks run
side by side. A VM is built again when the content of what it is made from
changes. Each step writes its output to `build/`.

`mrubyc32_large`, `mrubyc64_large` and `femtoruby_large` fail, and so does
`rake test`: they go past the sizes in "Limits on mruby/c", where mruby/c
raises nothing
([#5](https://github.com/minishibakobo/picoruby-msgpack/issues/5)).

## License

MIT
