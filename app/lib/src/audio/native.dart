// SPDX-License-Identifier: AGPL-3.0-only
import 'dart:ffi';

import 'package:ffi/ffi.dart';

typedef Handle = Pointer<Void>;
typedef Samples = Pointer<Float>;
typedef Packet = Pointer<Uint8>;

@Native<Handle Function(Int32)>(symbol: 'lt_devices')
external Handle devices(int simulated);
@Native<Void Function(Handle)>(symbol: 'lt_devices_free')
external void freeDevices(Handle d);
@Native<Pointer<Utf8> Function(Handle, Int32, Int32)>(symbol: 'lt_name')
external Pointer<Utf8> name(Handle d, int input, int i);
@Native<Handle Function(Handle, Int32, Int32)>(symbol: 'lt_open')
external Handle open(Handle d, int input, int i);
@Native<Void Function(Handle)>(symbol: 'lt_close')
external void close(Handle stream);
@Native<Int32 Function(Handle, Samples)>(symbol: 'lt_read', isLeaf: true)
external int read(Handle stream, Samples data);
@Native<Void Function(Handle)>(symbol: 'lt_discard_input', isLeaf: true)
external void discardInput(Handle stream);
@Native<Int32 Function(Handle)>(symbol: 'lt_queued', isLeaf: true)
external int queued(Handle stream);
@Native<Void Function(Handle, Samples)>(symbol: 'lt_write', isLeaf: true)
external void write(Handle stream, Samples data);
@Native<Handle Function(Int32)>(symbol: 'lt_encoder')
external Handle encoder(int bitrate);
@Native<Void Function(Handle)>(symbol: 'lt_encoder_free')
external void freeEncoder(Handle encoder);
@Native<Int32 Function(Handle, Samples, Packet)>(
  symbol: 'lt_encode',
  isLeaf: true,
)
external int encode(Handle encoder, Samples frame, Packet packet);
@Native<Void Function(Handle, Int32)>(symbol: 'lt_bitrate')
external void setBitrate(Handle encoder, int bitrate);

@Native<Handle Function()>(symbol: 'lt_decoder')
external Handle decoder();
@Native<Void Function(Handle)>(symbol: 'lt_decoder_free')
external void freeDecoder(Handle decoder);
@Native<Int32 Function(Handle, Packet, Int32, Samples)>(
  symbol: 'lt_decode',
  isLeaf: true,
)
external int decode(Handle decoder, Packet data, int length, Samples frame);
