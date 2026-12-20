import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../core/player_id.dart';
import '../services/app_services.dart';
import 'calibration_screen.dart';
import 'hider_screen.dart';
import 'seeker_screen.dart';
import 'theme.dart';
import 'widgets.dart';

class HomeScreen extends StatefulWidget {
  final AppServices services;
  const HomeScreen({super.key, required this.services});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  late final TextEditingController _num;
  late String _role;
  String? _error;

  @override
  void initState() {
    super.initState();
    final p = widget.services.settings.player;
    _num = TextEditingController(text: p == null ? '' : playerLabel(p));
    _role = widget.services.settings.role;
  }

  @override
  void dispose() {
    _num.dispose();
    super.dispose();
  }

  int? _validPlayer() {
    final n = parsePlayerInput(_num.text);
    setState(() => _error = n == null ? 'Enter a player number from 1 to 99.' : null);
    if (n != null) {
      widget.services.settings.player = n;
      _num.text = playerLabel(n);
    }
    return n;
  }

  void _go(Widget Function(int player) build) {
    FocusScope.of(context).unfocus();
    final n = _validPlayer();
    if (n == null) return;
    widget.services.settings.role = _role;
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => build(n)));
  }

  void _start() => _go(
    (n) => _role == 'hider'
        ? HiderScreen(services: widget.services, player: n)
        : SeekerScreen(services: widget.services, player: n),
  );

  @override
  Widget build(BuildContext context) {
    final c = PgColors.of(context);
    final s = widget.services;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: ListView(
              key: const Key('home-list'),
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
              children: [
                const Brand(),
                const SizedBox(height: 18),
                if (s.backend.isSimulated) ...[
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    decoration: BoxDecoration(color: c.surface2, borderRadius: BorderRadius.circular(10)),
                    child: Text(
                      'Demo mode: Bluetooth is simulated with four pretend Hiders. Nothing here is a real measurement.',
                      style: TextStyle(fontSize: 13, color: c.ink2),
                    ),
                  ),
                  const SizedBox(height: 14),
                ],
                const Text('Bluetooth tag test', style: TextStyle(fontSize: 28, fontWeight: FontWeight.w800)),
                const SizedBox(height: 4),
                Text(
                  'Can two phones tell “within 5 m” from “further away”? Set up this phone, then start.',
                  style: TextStyle(color: c.ink2),
                ),
                const SizedBox(height: 20),
                const Label('Player number'),
                const SizedBox(height: 6),
                TextField(
                  key: const Key('player-input'),
                  controller: _num,
                  keyboardType: TextInputType.number,
                  textInputAction: TextInputAction.done,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(2)],
                  style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w800, letterSpacing: 2),
                  decoration: InputDecoration(
                    hintText: 'e.g. 07',
                    hintStyle: TextStyle(color: c.ink2.withValues(alpha: 0.6), fontWeight: FontWeight.w500),
                    errorText: _error,
                  ),
                  onSubmitted: (_) => _validPlayer(),
                  // iPhone number pads have no Done key: close the keyboard on
                  // a tap elsewhere, or once both digits are typed.
                  onTapOutside: (_) => FocusScope.of(context).unfocus(),
                  onChanged: (v) {
                    if (v.length == 2) FocusScope.of(context).unfocus();
                  },
                ),
                const SizedBox(height: 18),
                const Label('Role'),
                const SizedBox(height: 6),
                _RoleCard(
                  key: const Key('role-hider'),
                  title: 'Hider',
                  body: 'Broadcast my player number.',
                  selected: _role == 'hider',
                  onTap: () => setState(() => _role = 'hider'),
                ),
                const SizedBox(height: 10),
                _RoleCard(
                  key: const Key('role-seeker'),
                  title: 'Seeker',
                  body: 'Scan for Hiders, see signal strength, Pulse to tag.',
                  selected: _role == 'seeker',
                  onTap: () => setState(() => _role = 'seeker'),
                ),
                const SizedBox(height: 20),
                FilledButton(
                  key: const Key('start'),
                  onPressed: _start,
                  child: Text(_role == 'hider' ? 'Start broadcasting' : 'Start scanning'),
                ),
                const SizedBox(height: 28),
                SectionCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Calibration', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
                      const SizedBox(height: 4),
                      Text(
                        'Use this phone as the Seeker to record signal strength from one Hider at set distances, then export a CSV.',
                        style: TextStyle(color: c.ink2),
                      ),
                      const SizedBox(height: 12),
                      OutlinedButton(
                        key: const Key('calibrate'),
                        onPressed: () => _go((n) => CalibrationScreen(services: s, player: n)),
                        child: const Text('Open calibration'),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                Text('This phone: ${s.device.model}, ${s.device.os}', style: TextStyle(fontSize: 12, color: c.ink2)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _RoleCard extends StatelessWidget {
  final String title;
  final String body;
  final bool selected;
  final VoidCallback onTap;
  const _RoleCard({super.key, required this.title, required this.body, required this.selected, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final c = PgColors.of(context);
    // Selected = the PLAYGROUND "chip on" style: ink card, light text.
    final onBg = Theme.of(context).colorScheme.onSurface;
    final onFg = Theme.of(context).scaffoldBackgroundColor;
    return Semantics(
      selected: selected,
      button: true,
      child: Material(
        color: selected ? onBg : Theme.of(context).colorScheme.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: selected ? onBg : c.line, width: selected ? 2 : 1),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(
              children: [
                Icon(
                  selected ? Icons.check_circle : Icons.radio_button_unchecked,
                  // Lime reads well on the ink card (light theme) but not on the
                  // white card (dark theme).
                  color: selected ? (Theme.of(context).brightness == Brightness.dark ? Pg.ink : Pg.lime) : c.ink2,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: selected ? onFg : null),
                      ),
                      Text(body, style: TextStyle(color: selected ? onFg.withValues(alpha: 0.85) : c.ink2)),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
