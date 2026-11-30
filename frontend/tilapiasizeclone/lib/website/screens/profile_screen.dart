import 'dart:convert';
import 'package:flutter/material.dart';

import '../../services/api_service.dart';
import '../../theme/web_colors.dart';
import '../../theme/mobile_theme.dart';
import '../services/image_picker.dart';


class WebProfileScreen extends StatefulWidget {
  const WebProfileScreen({
    super.key,
    required this.account,
    required this.onLogout,
    required this.onUpdated,
    required this.onAccountDeleted,
    this.onOpenAdmin,
  });

  final Map<String, dynamic> account;
  final ValueChanged<Map<String, dynamic>> onUpdated;
  final VoidCallback onLogout;
  final VoidCallback onAccountDeleted;
  final VoidCallback? onOpenAdmin;

  @override
  State<WebProfileScreen> createState() => _WebProfileScreenState();
}

class _WebProfileScreenState extends State<WebProfileScreen> {
  late Map<String, dynamic> _account = Map.of(widget.account);
  late final _username = TextEditingController(text: _value('username'));
  late final _farmName = TextEditingController(text: _value('farm_name'));
  late final _location = TextEditingController(text: _value('farm_location'));
  final _currentPassword = TextEditingController();
  final _newPassword = TextEditingController();
  final _confirmPassword = TextEditingController();
  bool _loading = false;
  bool _savingProfile = false;
  bool _savingPassword = false;
  bool _deletingAccount = false;
  bool _showPasswords = false;

  bool _pickingProfileImage = false;
  String? _profileMessage;
  String? _passwordMessage;
  bool _profileMessageError = false;
  bool _passwordMessageError = false;
  String? _deleteMessage;
  bool _deleteMessageError = false;

  String _value(String key) => _account[key]?.toString().trim() ?? '';

  @override
  void initState() {
    super.initState();
    _loadProfile();
  }

  @override
  void didUpdateWidget(WebProfileScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (identical(widget.account, oldWidget.account)) return;
    for (final field in {
      'username': _username,
      'farm_name': _farmName,
      'farm_location': _location,
    }.entries) {
      final latest = widget.account[field.key]?.toString() ?? '';
      if (field.value.text == _value(field.key) && field.value.text != latest) {
        field.value.text = latest;
      }
    }
    _account = Map.of(widget.account);
  }

  @override
  void dispose() {
    _username.dispose();
    _farmName.dispose();
    _location.dispose();
    _currentPassword.dispose();
    _newPassword.dispose();
    _confirmPassword.dispose();
    super.dispose();
  }

  Future<void> _loadProfile() async {
    if (!ApiService.hasSession) return;
    setState(() => _loading = true);
    try {
      final result = await ApiService.getProfile();
      if (!mounted) return;
      setState(() {
        _account = result;
        _username.text = _value('username');
        _farmName.text = _value('farm_name');
        _location.text = _value('farm_location');
      });
      widget.onUpdated(result);
    } on ApiException catch (error) {
      if (mounted) _profileNotice(error.message, isError: true);
    } catch (_) {
      if (mounted) {
        _profileNotice(
          'Could not load your profile. Try again.',
          isError: true,
        );
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _pickProfileImage() async {
    if (_pickingProfileImage) return;
    setState(() => _pickingProfileImage = true);
    try {
      final picked = await pickWebImage();
      if (!mounted || picked == null) return;
      final result = await ApiService.savePhoto(picked.bytes);
      if (!mounted) return;
      setState(() => _account = result);
      widget.onUpdated(result);
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(content: Text('Profile photo updated.')),
        );
    } catch (_) {
      if (mounted) _profileNotice('Could not save the profile photo.', isError: true);
    } finally {
      if (mounted) setState(() => _pickingProfileImage = false);
    }
  }

  Future<void> _saveProfile() async {
    if (_savingProfile) return;
    setState(() {
      _savingProfile = true;
      _profileMessage = null;
    });
    try {
      final result = await ApiService.updateProfile(
        username: _username.text,
        farmName: _farmName.text,
        farmLocation: _location.text,
      );
      if (!mounted) return;
      setState(() {
        _account = result;
        _username.text = _value('username');
        _farmName.text = _value('farm_name');
        _location.text = _value('farm_location');
      });
      widget.onUpdated(result);
      _profileNotice('Profile updated.');
    } on ApiException catch (error) {
      _profileNotice(error.message, isError: true);
    } catch (_) {
      _profileNotice('Unable to save your profile right now.', isError: true);
    } finally {
      if (mounted) setState(() => _savingProfile = false);
    }
  }

  Future<void> _savePassword() async {
    if (_savingPassword) return;
    final current = _currentPassword.text;
    final next = _newPassword.text;
    if (current.isEmpty) {
      _passwordNotice('Enter your current password.', isError: true);
      return;
    }
    if (next.length < 8) {
      _passwordNotice(
        'Use at least 8 characters for the new password.',
        isError: true,
      );
      return;
    }
    if (next == current) {
      _passwordNotice(
        'Choose a password different from your current one.',
        isError: true,
      );
      return;
    }
    if (next != _confirmPassword.text) {
      _passwordNotice('The new passwords do not match.', isError: true);
      return;
    }
    setState(() {
      _savingPassword = true;
      _passwordMessage = null;
    });
    try {
      await ApiService.changePassword(
        currentPassword: current,
        newPassword: next,
      );
      if (!mounted) return;
      _currentPassword.clear();
      _newPassword.clear();
      _confirmPassword.clear();
      await ApiService.clearSession();
      if (mounted) widget.onAccountDeleted();
    } on ApiException catch (error) {
      _passwordNotice(error.message, isError: true);
    } catch (_) {
      _passwordNotice(
        'Unable to update your password right now.',
        isError: true,
      );
    } finally {
      if (mounted) setState(() => _savingPassword = false);
    }
  }

  Future<void> _deleteAccount() async {
    if (_deletingAccount) return;
    final password = TextEditingController();
    var canConfirm = false;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          backgroundColor: context.screenSurface,
          title: const Text('Delete your account?'),
          content: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'This permanently deletes your profile, batches, images, measurements, and history. Enter your current password to verify this request.',
                  style: TextStyle(color: context.screenMuted, height: 1.45),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: password,
                  autofocus: true,
                  obscureText: true,
                  onChanged: (value) =>
                      setDialogState(() => canConfirm = value.isNotEmpty),
                  decoration: const InputDecoration(
                    labelText: 'Current password',
                    border: OutlineInputBorder(),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFFB23A48),
                foregroundColor: Colors.white,
              ),
              onPressed: canConfirm
                  ? () => Navigator.pop(dialogContext, true)
                  : null,
              child: const Text('Permanently delete'),
            ),
          ],
        ),
      ),
    );
    final currentPassword = password.text;
    password.dispose();
    if (confirmed != true || !mounted) return;

    setState(() {
      _deletingAccount = true;
      _deleteMessage = null;
    });
    try {
      await ApiService.deleteMyAccount(currentPassword: currentPassword);
      if (mounted) widget.onAccountDeleted();
    } on ApiException catch (error) {
      if (mounted) {
        setState(() {
          _deleteMessage = error.message;
          _deleteMessageError = true;
        });
      }
    } on ServerUnavailableException {
      if (mounted) {
        setState(() {
          _deleteMessage = 'Could not connect to the server.';
          _deleteMessageError = true;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _deleteMessage = 'Could not delete the account. Please try again.';
          _deleteMessageError = true;
        });
      }
    } finally {
      if (mounted) setState(() => _deletingAccount = false);
    }
  }

  void _profileNotice(String message, {bool isError = false}) => setState(() {
    _profileMessage = message;
    _profileMessageError = isError;
  });

  void _passwordNotice(String message, {bool isError = false}) => setState(() {
    _passwordMessage = message;
    _passwordMessageError = isError;
  });

  @override
  Widget build(BuildContext context) {
    final fullName = _value('username');
    final photo = _account['avatar_image'] as String?;
    final initial = fullName.isEmpty
        ? null
        : fullName.characters.first.toUpperCase();
    return LayoutBuilder(
      builder: (context, constraints) {
        final appearance = MobileAppearance.of(context);
        final twoColumns = constraints.maxWidth >= 900;
        final identity = Column(
          children: [
            Stack(
              clipBehavior: Clip.none,
              children: [
                CircleAvatar(
                  radius: 52,
                  backgroundColor: context.screenCard,
                  foregroundColor: context.screenInk,
                  backgroundImage: photo == null
                      ? null
                      : MemoryImage(base64Decode(photo)),
                  child: photo != null
                      ? null
                      : initial == null
                      ? const Icon(Icons.person_outline, size: 44)
                      : Text(initial, style: const TextStyle(fontSize: 34)),
                ),
                Positioned(
                  right: -2,
                  bottom: -2,
                  child: IconButton.filled(
                    tooltip: 'Choose profile photo',
                    onPressed: _pickingProfileImage ? null : _pickProfileImage,
                    icon: _pickingProfileImage
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.edit_outlined, size: 18),
                    style: IconButton.styleFrom(
                      backgroundColor: context.screenAccent,
                      foregroundColor: Colors.white,
                      minimumSize: const Size(36, 36),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              fullName.isEmpty ? 'Your profile' : fullName,
              style: TextStyle(
                color: context.screenInk,
                fontSize: 19,
                fontWeight: FontWeight.w700,
              ),
            ),
            Text(
              _value('email').isEmpty ? 'Email unavailable' : _value('email'),
              style: TextStyle(color: context.screenMuted, fontSize: 13),
            ),
          ],
        );
        final fullNameCard = _card('Account details', [
          _input(_username, 'Username (optional, unique)'),
          _input(_farmName, 'Farm name (optional)'),
          _input(_location, 'Farm location (optional)'),
          if (_profileMessage != null)
            _message(_profileMessage!, _profileMessageError),
          const SizedBox(height: 8),
          _actionButton(
            _savingProfile ? 'Saving…' : 'Save profile',
            onPressed: _savingProfile ? null : _saveProfile,
          ),
        ]);
        final passwordCard = _card('Change password', [
          _input(_currentPassword, 'Current password', password: true),
          _input(_newPassword, 'New password', password: true),
          _input(_confirmPassword, 'Confirm new password', password: true),
          Material(
            color: Colors.transparent,
            child: CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              value: _showPasswords,
              onChanged: (value) =>
                  setState(() => _showPasswords = value ?? false),
              activeColor: context.screenAccent,
              title: Text(
                'Show passwords',
                style: TextStyle(color: context.screenMuted, fontSize: 13),
              ),
              controlAffinity: ListTileControlAffinity.leading,
            ),
          ),
          if (_passwordMessage != null)
            _message(_passwordMessage!, _passwordMessageError),
          const SizedBox(height: 8),
          _actionButton(
            _savingPassword ? 'Updating…' : 'Update password',
            onPressed: _savingPassword ? null : _savePassword,
          ),
        ]);

        return SingleChildScrollView(
          padding: const EdgeInsets.only(bottom: 28),
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 4, bottom: 20),
                child: identity,
              ),
              if (appearance != null) ...[
                _card('Appearance', [DropdownButton<ThemeMode>(
                  isExpanded: true, value: appearance.mode,
                  items: const [
                    DropdownMenuItem(value: ThemeMode.system, child: Text('System')),
                    DropdownMenuItem(value: ThemeMode.light, child: Text('Light Mode')),
                  ],
                  onChanged: (mode) { if (mode != null) appearance.onChanged(mode); },
                )]),
                const SizedBox(height: 16),
              ],
              if (_loading)
                const Padding(
                  padding: EdgeInsets.all(12),
                  child: LinearProgressIndicator(),
                ),
              if (twoColumns)
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: fullNameCard),
                    const SizedBox(width: 20),
                    Expanded(child: passwordCard),
                  ],
                )
              else ...[
                fullNameCard,
                const SizedBox(height: 16),
                passwordCard,
              ],
              const SizedBox(height: 4),
              if (widget.onOpenAdmin != null && _value('role').toLowerCase() == 'admin') ...[
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: widget.onOpenAdmin,
                    icon: const Icon(Icons.admin_panel_settings_outlined),
                    label: const Text('Admin Panel'),
                    style: FilledButton.styleFrom(
                      backgroundColor: context.screenCard,
                      foregroundColor: context.screenInk,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
              ],
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: widget.onLogout,
                  icon: const Icon(Icons.logout),
                  label: const Text('Log out'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: context.screenInk,
                    side: BorderSide(color: context.screenInk.withValues(alpha: .2)),
                    padding: const EdgeInsets.symmetric(vertical: 14),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              _card('Delete account', [
                Text(
                  'Deleting your account permanently removes your profile, batches, and history. This action cannot be undone.',
                  style: TextStyle(
                    color: context.screenMuted,
                    fontSize: 13,
                    height: 1.5,
                  ),
                ),
                const SizedBox(height: 12),
                if (_deleteMessage != null)
                  _message(_deleteMessage!, _deleteMessageError),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: _deletingAccount ? null : _deleteAccount,
                    icon: _deletingAccount
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.delete_outline),
                    label: Text(
                      _deletingAccount ? 'Deleting…' : 'Delete my account',
                    ),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: const Color(0xFFFF9D9D),
                      side: const BorderSide(color: Color(0x73FF7878)),
                      padding: const EdgeInsets.symmetric(vertical: 14),
                    ),
                  ),
                ),
              ], danger: true),
            ],
          ),
        );
      },
    );
  }

  Widget _input(
    TextEditingController controller,
    String label, {
    bool password = false,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: TextField(
      controller: controller,
      obscureText: password && !_showPasswords,
      style: TextStyle(color: context.screenInk),
      decoration: InputDecoration(
        labelText: label,
        labelStyle: TextStyle(color: context.screenMuted),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
      ),
    ),
  );

  Widget _card(String title, List<Widget> children, {bool danger = false}) =>
      Container(
        width: double.infinity,
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: context.screenInk.withValues(alpha: .10),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: danger
                ? const Color(0x73FF7878)
                : context.screenInk.withValues(alpha: .14),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              title,
              style: TextStyle(
                color: danger ? Theme.of(context).colorScheme.error : context.screenInk,
                fontSize: 15,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 12),
            ...children,
          ],
        ),
      );

  Widget _actionButton(String label, {required VoidCallback? onPressed}) =>
      SizedBox(
        width: double.infinity,
        child: FilledButton(
          onPressed: onPressed,
          style: FilledButton.styleFrom(
            backgroundColor: context.screenAccent,
            foregroundColor: Colors.white,
            padding: const EdgeInsets.symmetric(vertical: 14),
          ),
          child: Text(label),
        ),
      );

  Widget _message(String text, bool error) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Text(
      text,
      style: TextStyle(
        color: error ? const Color(0xFFFF9D9D) : context.screenCompleted,
        fontSize: 12,
      ),
    ),
  );
}
