/// Build flavor for Slotline.
enum Flavor {
  /// Development environment targeting local Solana validator.
  dev,

  /// Staging environment targeting Solana Devnet.
  staging,

  /// Production environment targeting Solana Mainnet-Beta.
  prod;

  /// Whether this is the local development flavor.
  bool get isDev => this == Flavor.dev;

  /// Whether this is the production flavor.
  bool get isProd => this == Flavor.prod;
}
