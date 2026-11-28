import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../../../app/theme.dart';
import '../../../call/presentation/bloc/call_bloc.dart';
import '../../../call/presentation/bloc/call_event.dart';
import '../../../contacts/presentation/cubit/contacts_cubit.dart';
import '../../../contacts/presentation/cubit/contacts_state.dart';
import '../../../settings/presentation/pages/settings_page.dart';
import '../../../wallet/presentation/cubit/wallet_cubit.dart';
import '../../../wallet/presentation/cubit/wallet_state.dart';
import '../widgets/qr_contact_dialog.dart';

/// Main application screen featuring a genuine bottom navigation bar (no redirects),
/// dark mode toggle, and seamless tab switching between Home, Contacts, and Settings.
class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  int _navIndex = 0;

  T? _tryGetCubit<T extends StateStreamableSource<Object?>>(
    BuildContext context,
  ) {
    try {
      return context.read<T>();
    } catch (_) {
      return null;
    }
  }

  void _onBottomNavTapped(int index) {
    if (index == _navIndex) return;
    setState(() => _navIndex = index);
  }

  @override
  Widget build(BuildContext context) {
    final walletCubit = _tryGetCubit<WalletCubit>(context);
    final contactsCubit = _tryGetCubit<ContactsCubit>(context);
    final textPrimary = AppTheme.getTextPrimary(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      backgroundColor: AppTheme.getBackgroundColor(context),
      appBar: AppBar(
        titleSpacing: 16,
        leadingWidth: 0,
        leading: const SizedBox.shrink(),
        title: Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: Image.asset(
                'assets/slotline_logo.jpg',
                width: 32,
                height: 32,
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) => Container(
                  width: 32,
                  height: 32,
                  decoration: BoxDecoration(
                    color: AppTheme.primarySeed,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Center(
                    child: Text(
                      'S',
                      style: TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                        fontSize: 20,
                      ),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Text(
              'Slotline',
              style: TextStyle(
                color: textPrimary,
                fontSize: 22,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.5,
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Solana Broadcast Radio',
            icon: Icon(Icons.radio_rounded, color: textPrimary),
            onPressed: () => context.push('/broadcast'),
          ),
          // Dark Mode Toggle Button replacing the notification bell
          ValueListenableBuilder<ThemeMode>(
            valueListenable: appThemeNotifier,
            builder: (context, themeMode, _) {
              final activeDark = themeMode == ThemeMode.dark;
              return IconButton(
                tooltip: activeDark
                    ? 'Switch to Light Mode'
                    : 'Switch to Dark Mode',
                icon: Icon(
                  activeDark
                      ? Icons.light_mode_rounded
                      : Icons.dark_mode_rounded,
                  color: textPrimary,
                  size: 22,
                ),
                onPressed: () {
                  appThemeNotifier.value =
                      activeDark ? ThemeMode.light : ThemeMode.dark;
                },
              );
            },
          ),
          const SizedBox(width: 8),
        ],
      ),
      floatingActionButton: _navIndex == 1
          ? FloatingActionButton.extended(
              backgroundColor: AppTheme.primarySeed,
              foregroundColor: Colors.white,
              elevation: 3,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(28),
              ),
              onPressed: () => context.push('/contacts/add'),
              icon: const Icon(Icons.person_add_rounded, size: 20),
              label: const Text(
                'Add Contact',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
            )
          : null,
      bottomNavigationBar: Container(
        decoration: BoxDecoration(
          color: isDark ? AppTheme.darkSurface : Colors.white,
          border: Border(
            top: BorderSide(color: AppTheme.getBorderColor(context)),
          ),
        ),
        child: BottomNavigationBar(
          currentIndex: _navIndex,
          onTap: _onBottomNavTapped,
          backgroundColor: isDark ? AppTheme.darkSurface : Colors.white,
          elevation: 0,
          selectedItemColor: AppTheme.primarySeed,
          unselectedItemColor: AppTheme.getTextSecondary(context),
          selectedLabelStyle: const TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w700,
          ),
          unselectedLabelStyle: const TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w500,
          ),
          items: const [
            BottomNavigationBarItem(
              icon: Icon(Icons.home_rounded),
              label: 'Home',
            ),
            BottomNavigationBarItem(
              icon: Icon(Icons.people_outline_rounded),
              label: 'Contacts',
            ),
            BottomNavigationBarItem(
              icon: Icon(Icons.settings_outlined),
              label: 'Settings',
            ),
          ],
        ),
      ),
      body: IndexedStack(
        index: _navIndex,
        children: [
          _buildHomeTab(context, walletCubit, contactsCubit),
          _buildContactsTab(context, contactsCubit),
          const SettingsPage(showAppBar: false),
        ],
      ),
    );
  }

  Widget _buildHomeTab(
    BuildContext context,
    WalletCubit? walletCubit,
    ContactsCubit? contactsCubit,
  ) {
    return RefreshIndicator(
      color: AppTheme.primarySeed,
      onRefresh: () async {
        await walletCubit?.refreshBalance();
        await contactsCubit?.loadContacts();
      },
      child: ListView(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        children: [
          if (walletCubit != null) ...[
            _buildWalletCard(context),
            const SizedBox(height: 16),
          ],
          if (contactsCubit != null) ...[
            _buildMyContactCardBanner(context),
            const SizedBox(height: 20),
            _buildContactsPreviewSection(context),
          ] else
            const Center(
              child: Padding(
                padding: EdgeInsets.all(32),
                child: Text('Loading contacts...'),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildContactsTab(
    BuildContext context,
    ContactsCubit? contactsCubit,
  ) {
    final textPrimary = AppTheme.getTextPrimary(context);
    final textSecondary = AppTheme.getTextSecondary(context);

    return RefreshIndicator(
      color: AppTheme.primarySeed,
      onRefresh: () async {
        await contactsCubit?.loadContacts();
      },
      child: ListView(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Contacts',
                style: TextStyle(
                  color: textPrimary,
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.4,
                ),
              ),
              OutlinedButton.icon(
                onPressed: () => context.push('/contacts/add'),
                icon: const Icon(Icons.qr_code_scanner, size: 16),
                label: const Text('Scan QR'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppTheme.primarySeed,
                  side: const BorderSide(color: AppTheme.primarySeed),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          _buildMyContactCardBanner(context),
          const SizedBox(height: 20),
          BlocBuilder<ContactsCubit, ContactsState>(
            builder: (context, state) {
              if (state.contacts.isEmpty) {
                return Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(vertical: 40, horizontal: 20),
                  decoration: BoxDecoration(
                    color: AppTheme.getCardColor(context),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: AppTheme.getBorderColor(context)),
                  ),
                  child: Column(
                    children: [
                      Icon(
                        Icons.person_add_alt_1_outlined,
                        size: 48,
                        color: textSecondary,
                      ),
                      const SizedBox(height: 12),
                      Text(
                        'No Contacts Saved',
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 16,
                          color: textPrimary,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Scan a Solana peer contact card to make secure direct calls.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 13,
                          color: textSecondary,
                        ),
                      ),
                      const SizedBox(height: 16),
                      ElevatedButton.icon(
                        onPressed: () => context.push('/contacts/add'),
                        icon: const Icon(Icons.add, size: 18),
                        label: const Text('Add Contact'),
                      ),
                    ],
                  ),
                );
              }

              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'All Contacts (${state.contacts.length})',
                    style: TextStyle(
                      color: textPrimary,
                      fontWeight: FontWeight.w700,
                      fontSize: 15,
                    ),
                  ),
                  const SizedBox(height: 10),
                  ...state.contacts.map((contact) {
                    final shortFp = contact.fingerprint.length > 10
                        ? '...${contact.fingerprint.substring(contact.fingerprint.length - 8)}'
                        : contact.fingerprint;

                    return Container(
                      margin: const EdgeInsets.only(bottom: 10),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 12,
                      ),
                      decoration: BoxDecoration(
                        color: AppTheme.getCardColor(context),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                          color: AppTheme.getBorderColor(context),
                        ),
                      ),
                      child: Row(
                        children: [
                          CircleAvatar(
                            radius: 22,
                            backgroundColor: Theme.of(context).brightness ==
                                    Brightness.dark
                                ? const Color(0xFF2C2C2E)
                                : const Color(0xFFE5E7EB),
                            child: Text(
                              contact.name.isNotEmpty
                                  ? contact.name[0].toUpperCase()
                                  : '?',
                              style: TextStyle(
                                color: textPrimary,
                                fontWeight: FontWeight.w700,
                                fontSize: 16,
                              ),
                            ),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  contact.name,
                                  style: TextStyle(
                                    color: textPrimary,
                                    fontSize: 16,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  shortFp,
                                  style: TextStyle(
                                    fontFamily: 'monospace',
                                    fontSize: 12,
                                    color: textSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          // Phone Call Button
                          InkWell(
                            borderRadius: BorderRadius.circular(20),
                            onTap: () {
                              context
                                  .read<CallBloc>()
                                  .add(CallRequested(contact));
                            },
                            child: Container(
                              width: 40,
                              height: 40,
                              decoration: const BoxDecoration(
                                shape: BoxShape.circle,
                                color: Color(0xFFDCFCE7),
                              ),
                              child: const Icon(
                                Icons.phone_rounded,
                                size: 20,
                                color: AppTheme.liveGreen,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          // Video Call Button
                          InkWell(
                            borderRadius: BorderRadius.circular(20),
                            onTap: () {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(
                                    'Starting call with ${contact.name}...',
                                  ),
                                ),
                              );
                              context
                                  .read<CallBloc>()
                                  .add(CallRequested(contact));
                            },
                            child: Container(
                              width: 40,
                              height: 40,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: Theme.of(context).brightness ==
                                        Brightness.dark
                                    ? const Color(0xFF2C2C2E)
                                    : const Color(0xFFF3F4F6),
                              ),
                              child: Icon(
                                Icons.videocam_rounded,
                                size: 20,
                                color: textSecondary,
                              ),
                            ),
                          ),
                        ],
                      ),
                    );
                  }),
                ],
              );
            },
          ),
          const SizedBox(height: 40),
        ],
      ),
    );
  }

  Widget _buildWalletCard(BuildContext context) {
    final textPrimary = AppTheme.getTextPrimary(context);
    final textSecondary = AppTheme.getTextSecondary(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return BlocBuilder<WalletCubit, WalletState>(
      builder: (context, state) {
        final balanceSol = (state.balanceLamports / 1e9).toStringAsFixed(4);
        final address = state.account?.walletAddress ?? 'Loading...';
        final shortAddr = address.length > 12
            ? '${address.substring(0, 4)}...${address.substring(address.length - 4)}'
            : address;

        return Container(
          decoration: BoxDecoration(
            color: AppTheme.getCardColor(context),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: AppTheme.getBorderColor(context)),
            boxShadow: const [
              BoxShadow(
                color: Color(0x06000000),
                blurRadius: 10,
                offset: Offset(0, 4),
              ),
            ],
          ),
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Wallet Balance',
                    style: TextStyle(
                      color: textSecondary,
                      fontSize: 14,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  InkWell(
                    borderRadius: BorderRadius.circular(16),
                    onTap: () => context.read<WalletCubit>().refreshBalance(),
                    child: Padding(
                      padding: const EdgeInsets.all(4),
                      child: Icon(
                        Icons.refresh_rounded,
                        size: 20,
                        color: textSecondary,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                '$balanceSol SOL',
                style: TextStyle(
                  color: textPrimary,
                  fontSize: 32,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.6,
                ),
              ),
              const SizedBox(height: 12),
              // Address Pill
              Container(
                decoration: BoxDecoration(
                  color: isDark ? const Color(0xFF2C2C2E) : const Color(0xFFF3F4F6),
                  borderRadius: BorderRadius.circular(20),
                ),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 14,
                      height: 14,
                      decoration: const BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: LinearGradient(
                          colors: [Color(0xFF9945FF), Color(0xFF14F195)],
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      shortAddr,
                      style: TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: textPrimary,
                      ),
                    ),
                    const SizedBox(width: 8),
                    InkWell(
                      onTap: () {
                        Clipboard.setData(ClipboardData(text: address));
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text('Wallet address copied to clipboard'),
                          ),
                        );
                      },
                      child: Icon(
                        Icons.copy_rounded,
                        size: 15,
                        color: textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              if (state.isLowFundsWarning) ...[
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFEF2F2),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Text(
                    'Low balance (< 0.000015 SOL). Tap Send to request airdrop.',
                    style: TextStyle(
                      color: AppTheme.dangerRed,
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 18),
              // Send and Receive Action Buttons
              Row(
                children: [
                  Expanded(
                    child: ElevatedButton.icon(
                      onPressed: () {
                        context.read<WalletCubit>().requestAirdrop(100000000);
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text('Requested 0.1 SOL devnet/local airdrop'),
                          ),
                        );
                      },
                      icon: const Icon(
                        Icons.near_me_rounded,
                        size: 18,
                        color: Colors.white,
                      ),
                      label: const Text(
                        'Send',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppTheme.primarySeed,
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(24),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: ElevatedButton.icon(
                      onPressed: () => showContactCardQrDialog(context),
                      icon: Icon(
                        Icons.arrow_downward_rounded,
                        size: 18,
                        color: textPrimary,
                      ),
                      label: Text(
                        'Receive',
                        style: TextStyle(
                          color: textPrimary,
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: isDark
                            ? const Color(0xFF2C2C2E)
                            : const Color(0xFFEFEFEF),
                        elevation: 0,
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(24),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildMyContactCardBanner(BuildContext context) {
    final textPrimary = AppTheme.getTextPrimary(context);
    final textSecondary = AppTheme.getTextSecondary(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: () => showContactCardQrDialog(context),
      child: Container(
        decoration: BoxDecoration(
          color: AppTheme.getCardColor(context),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppTheme.getBorderColor(context)),
        ),
        padding: const EdgeInsets.all(14),
        child: Row(
          children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: isDark ? const Color(0xFF2C2C2E) : AppTheme.textPrimary,
                borderRadius: BorderRadius.circular(12),
              ),
              child: const Icon(
                Icons.qr_code_2_rounded,
                color: Colors.white,
                size: 26,
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'My Contact Card',
                    style: TextStyle(
                      color: textPrimary,
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Share your Solana identity',
                    style: TextStyle(
                      color: textSecondary,
                      fontSize: 13,
                    ),
                  ),
                ],
              ),
            ),
            Icon(
              Icons.chevron_right_rounded,
              color: textSecondary,
              size: 24,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildContactsPreviewSection(BuildContext context) {
    final textPrimary = AppTheme.getTextPrimary(context);
    final textSecondary = AppTheme.getTextSecondary(context);

    return BlocBuilder<ContactsCubit, ContactsState>(
      builder: (context, state) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'Contacts (${state.contacts.length})',
                  style: TextStyle(
                    color: textPrimary,
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                TextButton(
                  onPressed: () {
                    // Switches directly to the Contacts tab with zero page redirect!
                    setState(() => _navIndex = 1);
                  },
                  style: TextButton.styleFrom(
                    foregroundColor: AppTheme.primarySeed,
                    padding: EdgeInsets.zero,
                    minimumSize: const Size(50, 30),
                  ),
                  child: const Text(
                    'See all',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            if (state.contacts.isEmpty)
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(vertical: 36, horizontal: 20),
                decoration: BoxDecoration(
                  color: AppTheme.getCardColor(context),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: AppTheme.getBorderColor(context)),
                ),
                child: Column(
                  children: [
                    Icon(
                      Icons.person_add_alt_1_outlined,
                      size: 44,
                      color: textSecondary,
                    ),
                    const SizedBox(height: 10),
                    Text(
                      'No contacts yet',
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 15,
                        color: textPrimary,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Scan a peer QR code or paste their URI to make encrypted calls.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 13,
                        color: textSecondary,
                      ),
                    ),
                    const SizedBox(height: 14),
                    ElevatedButton.icon(
                      onPressed: () => context.push('/contacts/add'),
                      icon: const Icon(Icons.qr_code_scanner, size: 16),
                      label: const Text('Add Contact'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppTheme.primarySeed,
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(20),
                        ),
                      ),
                    ),
                  ],
                ),
              )
            else
              ...state.contacts.take(3).map((contact) {
                final shortFp = contact.fingerprint.length > 10
                    ? '...${contact.fingerprint.substring(contact.fingerprint.length - 8)}'
                    : contact.fingerprint;

                return Container(
                  margin: const EdgeInsets.only(bottom: 10),
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  decoration: BoxDecoration(
                    color: AppTheme.getCardColor(context),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: AppTheme.getBorderColor(context)),
                  ),
                  child: Row(
                    children: [
                      CircleAvatar(
                        radius: 22,
                        backgroundColor: Theme.of(context).brightness ==
                                Brightness.dark
                            ? const Color(0xFF2C2C2E)
                            : const Color(0xFFE5E7EB),
                        child: Text(
                          contact.name.isNotEmpty
                              ? contact.name[0].toUpperCase()
                              : '?',
                          style: TextStyle(
                            color: textPrimary,
                            fontWeight: FontWeight.w700,
                            fontSize: 16,
                          ),
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              contact.name,
                              style: TextStyle(
                                color: textPrimary,
                                fontSize: 16,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              shortFp,
                              style: TextStyle(
                                fontFamily: 'monospace',
                                fontSize: 12,
                                color: textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      // Phone Call Button
                      InkWell(
                        borderRadius: BorderRadius.circular(20),
                        onTap: () {
                          context.read<CallBloc>().add(CallRequested(contact));
                        },
                        child: Container(
                          width: 40,
                          height: 40,
                          decoration: const BoxDecoration(
                            shape: BoxShape.circle,
                            color: Color(0xFFDCFCE7),
                          ),
                          child: const Icon(
                            Icons.phone_rounded,
                            size: 20,
                            color: AppTheme.liveGreen,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      // Video Call Button
                      InkWell(
                        borderRadius: BorderRadius.circular(20),
                        onTap: () {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text('Starting call with ${contact.name}...'),
                            ),
                          );
                          context.read<CallBloc>().add(CallRequested(contact));
                        },
                        child: Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: Theme.of(context).brightness ==
                                    Brightness.dark
                                ? const Color(0xFF2C2C2E)
                                : const Color(0xFFF3F4F6),
                          ),
                          child: Icon(
                            Icons.videocam_rounded,
                            size: 20,
                            color: textSecondary,
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              }),
          ],
        );
      },
    );
  }
}
