import 'dart:convert';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import 'package:equatable/equatable.dart';
import 'package:slotline_protocol/slotline_protocol.dart';

/// Descriptor for a public Solana broadcast radio channel.
final class BroadcastChannel extends Equatable {
  const BroadcastChannel({
    required this.id,
    required this.name,
    required this.description,
    required this.frequencyLabel,
    this.isPreset = false,
  });

  /// 8-byte unique identifier for the broadcast channel on Solana.
  final Uint8List id;

  /// Human-readable title of the channel.
  final String name;

  /// Channel topic or description.
  final String description;

  /// Radio frequency / dial representation (e.g. "CH-01 • 88.5 FM").
  final String frequencyLabel;

  /// Whether this is a default built-in channel.
  final bool isPreset;

  /// 32-byte PDA routing address on Solana: H("slotline/broadcast/v1" || id).
  Uint8List get routingAddress => deriveBroadcastAddress(id);

  /// Derives a deterministic 8-byte channel identifier from any channel title.
  static Uint8List deriveIdFromName(String name) {
    final seed = 'slotline/broadcast/channel/v1/${name.trim().toLowerCase()}';
    final digest = sha256.convert(utf8.encode(seed)).bytes;
    return Uint8List.fromList(digest.sublist(0, 8));
  }

  /// Default built-in public radio channels.
  static List<BroadcastChannel> get defaultChannels => [
    BroadcastChannel(
      id: Uint8List.fromList([0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x01]),
      name: 'Global Walkie-Talkie',
      description: 'Open public channel for all Solana users worldwide.',
      frequencyLabel: 'CH-01 • 88.9 MHz',
      isPreset: true,
    ),
    BroadcastChannel(
      id: Uint8List.fromList([0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x02]),
      name: 'Solana Live Alpha',
      description: 'Ecosystem news, live market chatter, and protocol updates.',
      frequencyLabel: 'CH-02 • 94.3 MHz',
      isPreset: true,
    ),
    BroadcastChannel(
      id: Uint8List.fromList([0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x03]),
      name: 'Developers & Hackathon',
      description: 'Engineering voice room for builders and smart contract devs.',
      frequencyLabel: 'CH-03 • 101.5 MHz',
      isPreset: true,
    ),
    BroadcastChannel(
      id: Uint8List.fromList([0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x04]),
      name: 'Lofi Chill Lounge',
      description: 'Casual voice hangout and background community stream.',
      frequencyLabel: 'CH-04 • 107.9 MHz',
      isPreset: true,
    ),
  ];

  Map<String, dynamic> toJson() => {
    'id': base64Encode(id),
    'name': name,
    'description': description,
    'frequencyLabel': frequencyLabel,
    'isPreset': isPreset,
  };

  factory BroadcastChannel.fromJson(Map<String, dynamic> json) {
    return BroadcastChannel(
      id: base64Decode(json['id'] as String),
      name: json['name'] as String,
      description: json['description'] as String,
      frequencyLabel: json['frequencyLabel'] as String,
      isPreset: json['isPreset'] as bool? ?? false,
    );
  }

  @override
  List<Object?> get props => [id, name, description, frequencyLabel, isPreset];
}
