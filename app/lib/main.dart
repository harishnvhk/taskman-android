import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

const ch = MethodChannel('taskman/stats');
const _sharingChannel = MethodChannel('taskman/sharing');
const _clipboardPort = 47821;
const _maxClipboardBytes = 128 * 1024;
const _background = Color(0xFF0A1020);
const _surface = Color(0xFF121B2D);
const _muted = Color(0xFF9BAAC1);
const _cyan = Color(0xFF52D6D0);

void main() => runApp(const TaskmanApp());

class TaskmanApp extends StatelessWidget {
  const TaskmanApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Taskman',
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      scaffoldBackgroundColor: _background,
      colorScheme: ColorScheme.fromSeed(
        seedColor: _cyan,
        brightness: Brightness.dark,
        surface: _surface,
      ),
      cardTheme: const CardThemeData(
        color: _surface,
        elevation: 0,
        margin: EdgeInsets.zero,
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: _surface,
        indicatorColor: _cyan.withValues(alpha: 0.18),
        labelTextStyle: WidgetStateProperty.resolveWith(
          (states) => TextStyle(
            color: states.contains(WidgetState.selected) ? _cyan : _muted,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    ),
    home: const Home(),
  );
}

class Home extends StatefulWidget {
  const Home({super.key});

  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> {
  int tab = 0;
  bool pc = false;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 14),
            child: Row(
              children: [
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    color: _cyan.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: const Icon(Icons.monitor_heart, color: _cyan),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Taskman',
                        style: Theme.of(context).textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.5,
                        ),
                      ),
                      const Text(
                        'DEVICE HEALTH',
                        style: TextStyle(
                          color: _muted,
                          fontSize: 10,
                          letterSpacing: 1.4,
                        ),
                      ),
                    ],
                  ),
                ),
                if (!pc)
                  const Row(
                    children: [
                      Icon(Icons.circle, color: _cyan, size: 8),
                      SizedBox(width: 6),
                      Text(
                        'LIVE',
                        style: TextStyle(
                          color: _cyan,
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: SegmentedButton<bool>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(
                  value: false,
                  label: Text('This phone'),
                  icon: Icon(Icons.smartphone),
                ),
                ButtonSegment(
                  value: true,
                  label: Text('My PC'),
                  icon: Icon(Icons.computer),
                ),
              ],
              selected: {pc},
              onSelectionChanged: (selection) =>
                  setState(() => pc = selection.first),
            ),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: pc
                ? const MyPc()
                : IndexedStack(
                    index: tab,
                    children: const [Dashboard(), Apps()],
                  ),
          ),
        ],
      ),
    ),
    bottomNavigationBar: pc
        ? null
        : NavigationBar(
            selectedIndex: tab,
            onDestinationSelected: (index) => setState(() => tab = index),
            destinations: const [
              NavigationDestination(icon: Icon(Icons.speed), label: 'Overview'),
              NavigationDestination(icon: Icon(Icons.apps), label: 'Apps'),
            ],
          ),
  );
}

class MyPc extends StatefulWidget {
  const MyPc({super.key});

  @override
  State<MyPc> createState() => _MyPcState();
}

class _MyPcState extends State<MyPc> with WidgetsBindingObserver {
  final _server = ClipboardLanServer();
  Timer? _clipboardTimer;
  String? _pairingCode;
  String? _error;
  String? _lastClipboard;
  List<String> _addresses = [];
  bool _sharing = false;
  bool _connected = false;
  bool _syncEnabled = true;
  bool _starting = false;
  bool _readingClipboard = false;
  AppLifecycleState _lifecycle = AppLifecycleState.resumed;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _sharingChannel.setMethodCallHandler((call) async {
      if (call.method == 'stopSharing') {
        await _stopSharing();
      } else if (call.method == 'phoneClipboardChanged') {
        final text = call.arguments as String?;
        if (text != null && text != _lastClipboard) {
          _lastClipboard = text;
          if (utf8.encode(text).length <= _maxClipboardBytes) {
            _server.sendClipboard(text);
          }
        }
      }
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _clipboardTimer?.cancel();
    unawaited(_server.stop());
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _lifecycle = state;
    if (state == AppLifecycleState.resumed && _connected) {
      _pollClipboard();
    }
  }

  String _newPairingCode() {
    const alphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
    final random = math.Random.secure();
    return List.generate(
      12,
      (_) => alphabet[random.nextInt(alphabet.length)],
    ).join();
  }

  Future<void> _startSharing() async {
    if (_starting || _sharing) return;
    setState(() {
      _starting = true;
      _error = null;
    });
    final code = _newPairingCode();
    try {
      await _server.start(
        code: code,
        onClipboard: _receiveClipboard,
        onConnectionChanged: (connected) {
          if (!mounted) return;
          setState(() => _connected = connected);
          if (connected) _pollClipboard();
        },
        onError: (message) {
          if (mounted) setState(() => _error = message);
        },
      );
      final interfaces = await NetworkInterface.list(
        includeLoopback: false,
        type: InternetAddressType.IPv4,
      );
      final addresses =
          interfaces
              .expand((interface) => interface.addresses)
              .map((address) => address.address)
              .where((address) => address != '0.0.0.0')
              .toSet()
              .toList()
            ..sort();
      if (!mounted) {
        await _server.stop();
        return;
      }
      setState(() {
        _pairingCode = code;
        _addresses = addresses;
        _sharing = true;
        _starting = false;
      });
      await _sharingChannel.invokeMethod('startSharing');
      _clipboardTimer = Timer.periodic(
        const Duration(milliseconds: 500),
        (_) => _pollClipboard(),
      );
    } on SocketException catch (exception) {
      await _server.stop();
      if (mounted) {
        setState(() {
          _starting = false;
          _error = exception.message.isEmpty
              ? 'Could not start the LAN listener.'
              : exception.message;
        });
      }
    } catch (exception) {
      await _server.stop();
      if (mounted) {
        setState(() {
          _starting = false;
          _error = 'Could not start clipboard sharing: $exception';
        });
      }
    }
  }

  Future<void> _stopSharing() async {
    _clipboardTimer?.cancel();
    _clipboardTimer = null;
    await _server.stop();
    await _sharingChannel.invokeMethod('stopSharing');
    if (!mounted) return;
    setState(() {
      _sharing = false;
      _connected = false;
      _pairingCode = null;
      _addresses = [];
      _lastClipboard = null;
    });
  }

  Future<void> _pollClipboard() async {
    if (!_sharing || !_syncEnabled || !_connected || _readingClipboard)
      return;
    _readingClipboard = true;
    try {
      final data = await Clipboard.getData(Clipboard.kTextPlain);
      final text = data?.text;
      if (text == null || text == _lastClipboard) return;
      _lastClipboard = text;
      if (utf8.encode(text).length > _maxClipboardBytes) {
        if (mounted)
          setState(
            () => _error = 'Clipboard text exceeds the 128 KB sync limit.',
          );
        return;
      }
      _server.sendClipboard(text);
    } on PlatformException catch (exception) {
      if (mounted)
        setState(
          () => _error =
              exception.message ?? 'Could not read the phone clipboard.',
        );
    } finally {
      _readingClipboard = false;
    }
  }

  Future<void> _receiveClipboard(String text) async {
    if (!_syncEnabled || !_sharing)
      return;
    if (utf8.encode(text).length > _maxClipboardBytes) {
      if (mounted)
        setState(
          () => _error = 'The PC clipboard exceeds the 128 KB sync limit.',
        );
      return;
    }
    try {
      await Clipboard.setData(ClipboardData(text: text));
      _lastClipboard = text;
      if (mounted) setState(() => _error = null);
    } on PlatformException catch (exception) {
      if (mounted)
        setState(
          () => _error =
              exception.message ?? 'Could not update the phone clipboard.',
        );
    }
  }

  Future<void> _copyValue(String value, String label) async {
    await Clipboard.setData(ClipboardData(text: value));
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text('$label copied')));
  }

  @override
  Widget build(BuildContext context) {
    final addressText = _addresses.isEmpty
        ? 'No local IPv4 address found'
        : _addresses.join('\n');
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 28),
      children: [
        Text(
          'Clipboard over LAN',
          style: Theme.of(context).textTheme.headlineSmall
              ?.copyWith(fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 4),
        const Text(
          'Connect your PC to this phone’s hotspot, then pair over the local network.',
          style: TextStyle(color: _muted),
        ),
        const SizedBox(height: 18),
        Card(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      _connected ? Icons.link : Icons.wifi_tethering,
                      color: _connected ? _cyan : _muted,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        !_sharing
                            ? 'Not sharing'
                            : _connected
                            ? 'PC connected'
                            : 'Waiting for your PC',
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                    if (_sharing)
                      TextButton(
                        onPressed: _stopSharing,
                        child: const Text('Stop'),
                      )
                    else
                      FilledButton(
                        onPressed: _starting ? null : _startSharing,
                        child: _starting
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Text('Start'),
                      ),
                  ],
                ),
                if (_sharing) ...[
                  const Divider(height: 24),
                  _CopyableValue(
                    label: 'PHONE IP ADDRESS',
                    value: addressText,
                    onCopy: _addresses.isEmpty
                        ? null
                        : () =>
                              _copyValue(_addresses.first, 'Phone IP address'),
                  ),
                  const SizedBox(height: 14),
                  _CopyableValue(
                    label: 'PAIRING CODE',
                    value: _pairingCode ?? '',
                    onCopy: _pairingCode == null
                        ? null
                        : () => _copyValue(_pairingCode!, 'Pairing code'),
                  ),
                  const SizedBox(height: 8),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Sync text clipboard'),
                    subtitle: const Text(
                      'Shares text while Taskman is running or in the background.',
                    ),
                    value: _syncEnabled,
                    activeThumbColor: _cyan,
                    onChanged: (value) {
                      setState(() {
                        _syncEnabled = value;
                        _lastClipboard = null;
                      });
                      if (value) _pollClipboard();
                    },
                  ),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),
        Card(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Row(
                  children: [
                    Icon(Icons.computer, color: _cyan, size: 19),
                    SizedBox(width: 8),
                    Text(
                      'Set up the PC',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                const Text(
                  '1. Connect the laptop to this phone’s hotspot.\n2. Start sharing above.\n3. On the laptop, run the companion script from this project folder:',
                  style: TextStyle(color: _muted, height: 1.5),
                ),
                const SizedBox(height: 10),
                SelectableText(
                  'powershell.exe -STA -ExecutionPolicy Bypass -File .\\taskman-clipboard.ps1',
                  style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
                ),
                const SizedBox(height: 6),
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton.icon(
                    onPressed: () => _copyValue(
                      'powershell.exe -STA -ExecutionPolicy Bypass -File .\\taskman-clipboard.ps1',
                      'Command',
                    ),
                    icon: const Icon(Icons.copy, size: 16),
                    label: const Text('Copy command'),
                  ),
                ),
                const Text(
                  'Enter the phone IP address and pairing code shown above when prompted.',
                  style: TextStyle(color: _muted, height: 1.5),
                ),
              ],
            ),
          ),
        ),
        if (_error != null) ...[
          const SizedBox(height: 12),
          Text(_error!, style: const TextStyle(color: Color(0xFFFF9A9A))),
        ],
        const SizedBox(height: 12),
        const Text(
          'Text only, up to 128 KB. Sharing remains active while Taskman is running in the background and stops when the app is closed or Stop is selected. Pair only on a trusted hotspot; LAN traffic is not encrypted.',
          style: TextStyle(color: _muted, fontSize: 11, height: 1.5),
        ),
      ],
    );
  }
}

class _CopyableValue extends StatelessWidget {
  const _CopyableValue({
    required this.label,
    required this.value,
    required this.onCopy,
  });

  final String label;
  final String value;
  final VoidCallback? onCopy;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        label,
        style: const TextStyle(color: _muted, fontSize: 10, letterSpacing: 1),
      ),
      const SizedBox(height: 4),
      Row(
        children: [
          Expanded(
            child: SelectableText(
              value,
              style: const TextStyle(fontFamily: 'monospace', fontSize: 15),
            ),
          ),
          IconButton(
            tooltip: 'Copy $label',
            onPressed: onCopy,
            icon: const Icon(Icons.copy, size: 18),
          ),
        ],
      ),
    ],
  );
}

class ClipboardLanServer {
  ServerSocket? _server;
  StreamSubscription<Socket>? _serverSubscription;
  Socket? _client;
  StreamSubscription<String>? _clientSubscription;
  String? _pairingCode;
  bool _authenticated = false;
  bool _ready = false;
  late Future<void> Function(String) _onClipboard;
  late void Function(bool) _onConnectionChanged;
  late void Function(String) _onError;

  Future<void> start({
    required String code,
    required Future<void> Function(String) onClipboard,
    required void Function(bool) onConnectionChanged,
    required void Function(String) onError,
  }) async {
    _pairingCode = code;
    _onClipboard = onClipboard;
    _onConnectionChanged = onConnectionChanged;
    _onError = onError;
    _server = await ServerSocket.bind(InternetAddress.anyIPv4, _clipboardPort);
    _serverSubscription = _server!.listen(
      _accept,
      onError: (Object error) => _onError('LAN listener error: $error'),
    );
  }

  void _accept(Socket socket) {
    if (_client != null) {
      socket.destroy();
      return;
    }
    _client = socket;
    _authenticated = false;
    _ready = false;
    _clientSubscription = socket
        .cast<List<int>>()
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen(
          (line) async {
            if (line.length > _maxClipboardBytes) {
              _onError('PC sent a message that exceeds the sync limit.');
              socket.destroy();
              return;
            }
            try {
              final message = jsonDecode(line);
              if (message is! Map<String, dynamic>)
                throw const FormatException('Expected a JSON object.');
              if (!_authenticated) {
                if (message['type'] != 'hello' ||
                    message['code'] != _pairingCode) {
                  socket.destroy();
                  return;
                }
                _authenticated = true;
                socket.write('{"type":"ready"}\n');
                return;
              }
              if (!_ready) {
                if (message['type'] != 'initial' ||
                    message['text'] is! String) {
                  throw const FormatException(
                    'Expected the initial clipboard message.',
                  );
                }
                final initialText = message['text'] as String;
                if (initialText.isNotEmpty) await _onClipboard(initialText);
                _ready = true;
                _onConnectionChanged(true);
                return;
              }
              if (message['type'] != 'clipboard' ||
                  message['text'] is! String) {
                throw const FormatException(
                  'Expected a clipboard text message.',
                );
              }
              await _onClipboard(message['text'] as String);
            } on FormatException catch (exception) {
              _onError('Invalid PC message: ${exception.message}');
              socket.destroy();
            } on TypeError {
              _onError('PC sent a message with an unexpected format.');
              socket.destroy();
            }
          },
          onError: (Object error) {
            if (identical(_client, socket))
              _onError('PC connection error: $error');
          },
          onDone: () {
            if (identical(_client, socket)) {
              _client = null;
              _authenticated = false;
              if (_ready) _onConnectionChanged(false);
              _ready = false;
            }
          },
          cancelOnError: true,
        );
  }

  void sendClipboard(String text) {
    final client = _client;
    if (!_ready || client == null) return;
    if (utf8.encode(text).length > _maxClipboardBytes) {
      _onError('Clipboard text exceeds the 128 KB sync limit.');
      return;
    }
    client.write('${jsonEncode({'type': 'clipboard', 'text': text})}\n');
  }

  Future<void> stop() async {
    final socket = _client;
    _client = null;
    _authenticated = false;
    _ready = false;
    await _clientSubscription?.cancel();
    _clientSubscription = null;
    socket?.destroy();
    await _serverSubscription?.cancel();
    _serverSubscription = null;
    await _server?.close();
    _server = null;
    _pairingCode = null;
  }
}

class Dashboard extends StatefulWidget {
  const Dashboard({super.key});

  @override
  State<Dashboard> createState() => _DashState();
}

class _DashState extends State<Dashboard> {
  Map<String, dynamic>? stats;
  String? error;
  Timer? timer;
  int? previousRx;
  int? previousTx;
  int? previousSampleTime;
  bool polling = false;
  double? downloadBytesPerSecond;
  double? uploadBytesPerSecond;

  final cpuHistory = <double>[];
  final ramHistory = <double>[];
  final diskHistory = <double>[];
  final batteryHistory = <double>[];
  final downloadHistory = <double>[];
  final uploadHistory = <double>[];

  @override
  void initState() {
    super.initState();
    poll();
    timer = Timer.periodic(const Duration(seconds: 1), (_) => poll());
  }

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  void _append(List<double> values, double value) {
    values.add(value);
    if (values.length > 60) values.removeAt(0);
  }

  double _percent(num used, num total) {
    if (!total.isFinite || total <= 0 || !used.isFinite) return 0;
    return (used / total * 100).clamp(0, 100).toDouble();
  }

  Future<void> poll() async {
    if (polling) return;
    polling = true;
    try {
      final current = await ch.invokeMapMethod<String, dynamic>('stats');
      if (!mounted || current == null) return;

      final rx = (current['rx'] as num?)?.toInt() ?? -1;
      final tx = (current['tx'] as num?)?.toInt() ?? -1;
      final sampleTime = (current['networkSampleTime'] as num?)?.toInt() ?? -1;
      double? nextDownloadRate;
      double? nextUploadRate;
      if (rx >= 0 &&
          tx >= 0 &&
          sampleTime >= 0 &&
          previousRx != null &&
          previousTx != null &&
          previousSampleTime != null) {
        final seconds = (sampleTime - previousSampleTime!) / 1000000000;
        if (seconds > 0 && rx >= previousRx! && tx >= previousTx!) {
          nextDownloadRate = (rx - previousRx!) / seconds;
          nextUploadRate = (tx - previousTx!) / seconds;
        }
      }
      downloadBytesPerSecond = nextDownloadRate;
      uploadBytesPerSecond = nextUploadRate;
      previousRx = rx >= 0 ? rx : null;
      previousTx = tx >= 0 ? tx : null;
      previousSampleTime = rx >= 0 && tx >= 0 && sampleTime >= 0
          ? sampleTime
          : null;

      final cpu = (current['cpuFrequency'] as num?)?.toDouble() ?? -1;
      final ramTotal = (current['ramTotal'] as num?)?.toDouble() ?? 0;
      final ramFree = (current['ramFree'] as num?)?.toDouble() ?? 0;
      final swapTotal = (current['swapTotal'] as num?)?.toDouble() ?? -1;
      final swapFree = (current['swapFree'] as num?)?.toDouble() ?? -1;
      final diskTotal = (current['diskTotal'] as num?)?.toDouble() ?? 0;
      final diskFree = (current['diskFree'] as num?)?.toDouble() ?? 0;
      final battery = (current['battery'] as num?)?.toDouble() ?? -1;
      if (cpu >= 0) _append(cpuHistory, cpu.clamp(0, 100).toDouble());
      final hasSwapData =
          swapTotal >= 0 && swapFree >= 0 && swapFree <= swapTotal;
      final memoryTotal = ramTotal + (hasSwapData ? swapTotal : 0);
      final memoryAvailable = ramFree + (hasSwapData ? swapFree : 0);
      if (memoryTotal > 0)
        _append(
          ramHistory,
          _percent(memoryTotal - memoryAvailable, memoryTotal),
        );
      if (diskTotal > 0)
        _append(diskHistory, _percent(diskTotal - diskFree, diskTotal));
      if (battery >= 0)
        _append(batteryHistory, battery.clamp(0, 100).toDouble());
      if (nextDownloadRate != null && nextUploadRate != null) {
        _append(downloadHistory, nextDownloadRate);
        _append(uploadHistory, nextUploadRate);
      }

      setState(() {
        stats = current;
        error = null;
      });
    } on PlatformException catch (exception) {
      if (!mounted) return;
      setState(
        () => error = exception.message ?? 'Could not read device statistics.',
      );
    } on TypeError {
      if (!mounted) return;
      setState(() => error = 'Device statistics returned an unexpected value.');
    } on MissingPluginException {
      if (!mounted) return;
      setState(() => error = 'The device statistics service is unavailable.');
    } finally {
      polling = false;
    }
  }

  String _gib(num bytes) => bytes.isFinite && bytes >= 0
      ? (bytes / 1073741824).toStringAsFixed(1)
      : '—';

  @override
  Widget build(BuildContext context) {
    final m = stats;
    if (m == null) {
      return Center(
        child: error == null
            ? const CircularProgressIndicator(color: _cyan)
            : _LoadError(message: error!, onRetry: poll),
      );
    }

    final ramTotal = (m['ramTotal'] as num?) ?? 0;
    final ramFree = (m['ramFree'] as num?) ?? 0;
    final swapTotal = (m['swapTotal'] as num?) ?? -1;
    final swapFree = (m['swapFree'] as num?) ?? -1;
    final diskTotal = (m['diskTotal'] as num?) ?? 0;
    final diskFree = (m['diskFree'] as num?) ?? 0;
    final cpu = (m['cpuFrequency'] as num?)?.toDouble() ?? -1;
    final battery = (m['battery'] as num?)?.toDouble() ?? -1;
    final batteryTemp = (m['batteryTemp'] as num?)?.toDouble();
    final charging = m['charging'] == true;
    final hasSwapData =
        swapTotal >= 0 && swapFree >= 0 && swapFree <= swapTotal;
    final memoryTotal = ramTotal + (hasSwapData ? swapTotal : 0);
    final memoryAvailable = ramFree + (hasSwapData ? swapFree : 0);
    final ramUsed = memoryTotal > 0
        ? _percent(memoryTotal - memoryAvailable, memoryTotal)
        : null;
    final ramDetail = ramTotal <= 0
        ? 'Memory data unavailable'
        : 'Physical ${_gib((ramTotal - ramFree).clamp(0, ramTotal))}/${_gib(ramTotal)} GiB used\n'
              '${!hasSwapData
                  ? 'Extended: unavailable'
                  : swapTotal == 0
                  ? 'Extended: no swap detected'
                  : 'Extended ${_gib((swapTotal - swapFree).clamp(0, swapTotal))}/${_gib(swapTotal)} GiB used'}';
    final diskUsed = diskTotal > 0
        ? _percent(diskTotal - diskFree, diskTotal)
        : null;
    final batteryValue = battery >= 0 ? battery.clamp(0, 100).toDouble() : null;

    return RefreshIndicator(
      color: _cyan,
      onRefresh: poll,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 28),
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Performance',
                  style: Theme.of(context).textTheme.headlineSmall
                      ?.copyWith(fontWeight: FontWeight.w800),
                ),
              ),
              Text(
                'Updates every second',
                style: Theme.of(context).textTheme.labelSmall
                    ?.copyWith(color: _muted),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            'Live readings from this device',
            style: Theme.of(context).textTheme.bodyMedium
                ?.copyWith(color: _muted),
          ),
          const SizedBox(height: 18),
          LayoutBuilder(
            builder: (context, constraints) {
              final columns = constraints.maxWidth >= 600 ? 3 : 2;
              final cardWidth =
                  (constraints.maxWidth - 12 * (columns - 1)) / columns;
              return GridView.count(
                crossAxisCount: columns,
                crossAxisSpacing: 12,
                mainAxisSpacing: 12,
                childAspectRatio: cardWidth / 180,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                children: [
                  _MetricCard(
                    title: 'CPU frequency',
                    value: cpu < 0 ? 'N/A' : '${cpu.toStringAsFixed(0)}%',
                    detail: cpu < 0
                        ? 'Clock data unavailable'
                        : 'Average of max clock · not utilization',
                    color: _cyan,
                    history: cpuHistory,
                    chartMax: 100,
                    icon: Icons.memory,
                  ),
                  _MetricCard(
                    title: 'Memory',
                    value: ramUsed == null
                        ? 'N/A'
                        : '${ramUsed.toStringAsFixed(0)}%',
                    detail: ramDetail,
                    color: const Color(0xFFB79CFF),
                    history: ramHistory,
                    chartMax: 100,
                    icon: Icons.layers,
                    progress: ramUsed == null ? null : ramUsed / 100,
                  ),
                  _MetricCard(
                    title: 'Storage',
                    value: diskUsed == null
                        ? 'N/A'
                        : '${diskUsed.toStringAsFixed(0)}%',
                    detail: diskTotal <= 0
                        ? 'Storage data unavailable'
                        : '${_gib(diskFree)} GiB available of ${_gib(diskTotal)} GiB',
                    color: const Color(0xFFFFB86B),
                    history: diskHistory,
                    chartMax: 100,
                    icon: Icons.storage,
                    progress: diskUsed == null ? null : diskUsed / 100,
                  ),
                  _MetricCard(
                    title: 'Battery',
                    value: batteryValue == null
                        ? 'N/A'
                        : '${batteryValue.toStringAsFixed(0)}%',
                    detail:
                        '${batteryTemp == null || batteryTemp < 0 ? 'Temperature unavailable' : '${batteryTemp.toStringAsFixed(1)} °C'} · ${charging ? 'Charging' : 'On battery'}',
                    color: const Color(0xFF71D9A5),
                    history: batteryHistory,
                    chartMax: 100,
                    icon: charging
                        ? Icons.battery_charging_full
                        : Icons.battery_5_bar,
                    progress: batteryValue == null ? null : batteryValue / 100,
                  ),
                ],
              );
            },
          ),
          const SizedBox(height: 12),
          _NetworkCard(
            downloadBytesPerSecond: downloadBytesPerSecond,
            uploadBytesPerSecond: uploadBytesPerSecond,
            downloads: downloadHistory,
            uploads: uploadHistory,
          ),
          if (error != null) ...[
            const SizedBox(height: 12),
            Text(error!, style: const TextStyle(color: Color(0xFFFF9A9A))),
          ],
          const SizedBox(height: 18),
          const Text(
            'Memory and storage percentages are calculated from total minus available space. CPU frequency is not CPU utilization.',
            style: TextStyle(color: _muted, fontSize: 11, height: 1.45),
          ),
        ],
      ),
    );
  }
}

class _MetricCard extends StatelessWidget {
  const _MetricCard({
    required this.title,
    required this.value,
    required this.detail,
    required this.color,
    required this.history,
    required this.chartMax,
    required this.icon,
    this.progress,
  });

  final String title;
  final String value;
  final String detail;
  final Color color;
  final List<double> history;
  final double chartMax;
  final IconData icon;
  final double? progress;

  @override
  Widget build(BuildContext context) => Card(
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
    child: Padding(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 17, color: color),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: _muted,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              value,
              style: const TextStyle(
                fontSize: 28,
                height: 1,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.8,
              ),
            ),
          ),
          const SizedBox(height: 7),
          Text(
            detail,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: _muted, fontSize: 10, height: 1.3),
          ),
          if (progress != null) ...[
            const SizedBox(height: 10),
            ClipRRect(
              borderRadius: BorderRadius.circular(5),
              child: LinearProgressIndicator(
                value: progress!.clamp(0, 1).toDouble(),
                minHeight: 5,
                backgroundColor: Colors.white.withValues(alpha: 0.08),
                color: color,
              ),
            ),
          ],
          const Spacer(),
          SizedBox(
            height: 46,
            width: double.infinity,
            child: CustomPaint(
              painter: _SparkPainter(
                values: history,
                color: color,
                maxValue: chartMax,
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

class _NetworkCard extends StatelessWidget {
  const _NetworkCard({
    required this.downloadBytesPerSecond,
    required this.uploadBytesPerSecond,
    required this.downloads,
    required this.uploads,
  });

  final double? downloadBytesPerSecond;
  final double? uploadBytesPerSecond;
  final List<double> downloads;
  final List<double> uploads;

  @override
  Widget build(BuildContext context) => Card(
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.swap_vert, color: Color(0xFF70B7FF), size: 19),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  'Network',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
              Text(
                'peak ${_formatNetworkRate(_peakRate)}',
                style: TextStyle(
                  color: _muted.withValues(alpha: 0.85),
                  fontSize: 10,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: _NetworkValue(
                  label: 'DOWNLOAD',
                  value: downloadBytesPerSecond,
                  color: const Color(0xFF70B7FF),
                  icon: Icons.south,
                ),
              ),
              const SizedBox(width: 18),
              Expanded(
                child: _NetworkValue(
                  label: 'UPLOAD',
                  value: uploadBytesPerSecond,
                  color: const Color(0xFFB79CFF),
                  icon: Icons.north,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          SizedBox(
            height: 76,
            width: double.infinity,
            child: CustomPaint(
              painter: _DualSparkPainter(
                first: downloads,
                second: uploads,
                firstColor: const Color(0xFF70B7FF),
                secondColor: const Color(0xFFB79CFF),
              ),
            ),
          ),
          const Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.circle, size: 7, color: Color(0xFF70B7FF)),
              SizedBox(width: 5),
              Text('Download', style: TextStyle(color: _muted, fontSize: 10)),
              SizedBox(width: 14),
              Icon(Icons.circle, size: 7, color: Color(0xFFB79CFF)),
              SizedBox(width: 5),
              Text('Upload', style: TextStyle(color: _muted, fontSize: 10)),
            ],
          ),
        ],
      ),
    ),
  );

  double get _peakRate {
    final downloadPeak = downloads.isEmpty
        ? 0.0
        : downloads.reduce((a, b) => math.max(a, b).toDouble());
    final uploadPeak = uploads.isEmpty
        ? 0.0
        : uploads.reduce((a, b) => math.max(a, b).toDouble());
    return math.max(downloadPeak, uploadPeak).toDouble();
  }
}

class _NetworkValue extends StatelessWidget {
  const _NetworkValue({
    required this.label,
    required this.value,
    required this.color,
    required this.icon,
  });

  final String label;
  final double? value;
  final Color color;
  final IconData icon;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Icon(icon, color: color, size: 16),
      const SizedBox(width: 7),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: const TextStyle(
                color: _muted,
                fontSize: 9,
                letterSpacing: 1,
              ),
            ),
            SizedBox(
              width: double.infinity,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  value == null ? 'N/A' : _formatNetworkRate(value!),
                  style: TextStyle(
                    color: color,
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.4,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    ],
  );
}

String _formatNetworkRate(double bytesPerSecond) {
  if (!bytesPerSecond.isFinite || bytesPerSecond < 0) return 'N/A';
  final bitsPerSecond = bytesPerSecond * 8;
  if (bitsPerSecond >= 1000000000)
    return '${(bitsPerSecond / 1000000000).toStringAsFixed(2)} Gbps';
  if (bitsPerSecond >= 1000000)
    return '${(bitsPerSecond / 1000000).toStringAsFixed(2)} Mbps';
  if (bitsPerSecond >= 1000)
    return '${(bitsPerSecond / 1000).toStringAsFixed(2)} Kbps';
  return '${bitsPerSecond.toStringAsFixed(0)} bps';
}

class _SparkPainter extends CustomPainter {
  const _SparkPainter({
    required this.values,
    required this.color,
    required this.maxValue,
  });

  final List<double> values;
  final Color color;
  final double maxValue;
  @override
  void paint(Canvas canvas, Size size) {
    _drawGrid(canvas, size);
    if (values.length < 2) {
      _drawEmptyLabel(canvas, size, 'Collecting data');
      return;
    }
    final points = _points(values, size, maxValue);
    final line = Path()..moveTo(points.first.dx, points.first.dy);
    for (final point in points.skip(1)) {
      line.lineTo(point.dx, point.dy);
    }
    final fill = Path.from(line)
      ..lineTo(points.last.dx, size.height)
      ..lineTo(points.first.dx, size.height)
      ..close();
    canvas.drawPath(
      fill,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [color.withValues(alpha: 0.24), color.withValues(alpha: 0)],
        ).createShader(Offset.zero & size),
    );
    canvas.drawPath(
      line,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
    final last = points.last;
    canvas.drawCircle(last, 3, Paint()..color = color);
  }

  @override
  bool shouldRepaint(covariant _SparkPainter oldDelegate) => true;
}

class _DualSparkPainter extends CustomPainter {
  const _DualSparkPainter({
    required this.first,
    required this.second,
    required this.firstColor,
    required this.secondColor,
  });

  final List<double> first;
  final List<double> second;
  final Color firstColor;
  final Color secondColor;

  @override
  void paint(Canvas canvas, Size size) {
    _drawGrid(canvas, size);
    if (first.length < 2 || second.length < 2) {
      _drawEmptyLabel(canvas, size, 'Collecting network samples');
      return;
    }
    final firstMaximum = first.reduce((a, b) => math.max(a, b).toDouble());
    final secondMaximum = second.reduce((a, b) => math.max(a, b).toDouble());
    final maximum = math
        .max(0.01, math.max(firstMaximum, secondMaximum))
        .toDouble();
    _drawSeries(canvas, size, first, maximum, firstColor);
    _drawSeries(canvas, size, second, maximum, secondColor);
  }

  @override
  bool shouldRepaint(covariant _DualSparkPainter oldDelegate) => true;
}

List<Offset> _points(List<double> values, Size size, double maxValue) {
  final safeMax = maxValue > 0 ? maxValue : 1.0;
  return List.generate(values.length, (index) {
    final value = values[index].isFinite
        ? values[index].clamp(0, safeMax).toDouble()
        : 0.0;
    return Offset(
      size.width * index / (values.length - 1),
      size.height * (1 - value / safeMax),
    );
  });
}

void _drawSeries(
  Canvas canvas,
  Size size,
  List<double> values,
  double maximum,
  Color color,
) {
  final points = _points(values, size, maximum);
  final path = Path()..moveTo(points.first.dx, points.first.dy);
  for (final point in points.skip(1)) {
    path.lineTo(point.dx, point.dy);
  }
  canvas.drawPath(
    path,
    Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round,
  );
}

void _drawGrid(Canvas canvas, Size size) {
  final paint = Paint()
    ..color = Colors.white.withValues(alpha: 0.07)
    ..strokeWidth = 1;
  for (var i = 1; i < 4; i++) {
    final y = size.height * i / 4;
    canvas.drawLine(Offset(0, y), Offset(size.width, y), paint);
  }
}

void _drawEmptyLabel(Canvas canvas, Size size, String label) {
  final text = TextPainter(
    text: TextSpan(
      text: label,
      style: const TextStyle(color: _muted, fontSize: 10),
    ),
    textDirection: TextDirection.ltr,
  )..layout();
  text.paint(canvas, Offset(0, (size.height - text.height) / 2));
}

class _LoadError extends StatelessWidget {
  const _LoadError({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(28),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Icon(
          Icons.warning_amber_rounded,
          color: Color(0xFFFF9A9A),
          size: 36,
        ),
        const SizedBox(height: 12),
        Text(
          message,
          textAlign: TextAlign.center,
          style: const TextStyle(color: _muted),
        ),
        const SizedBox(height: 12),
        FilledButton.tonal(onPressed: onRetry, child: const Text('Try again')),
      ],
    ),
  );
}

class Apps extends StatefulWidget {
  const Apps({super.key});

  @override
  State<Apps> createState() => _AppsState();
}

class _AppsState extends State<Apps> {
  List<dynamic> list = [];
  bool loading = true;
  String? error;
  final TextEditingController _searchController = TextEditingController();
  String _query = '';

  @override
  void initState() {
    super.initState();
    _loadApps();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadApps() async {
    try {
      final apps = await ch.invokeListMethod<dynamic>('apps');
      if (mounted)
        setState(() {
          list = apps ?? [];
          loading = false;
          error = null;
        });
    } on PlatformException catch (exception) {
      if (mounted)
        setState(() {
          loading = false;
          error = exception.message ?? 'Could not load apps.';
        });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (loading)
      return const Center(child: CircularProgressIndicator(color: _cyan));
    if (error != null) return _LoadError(message: error!, onRetry: _loadApps);
    if (list.isEmpty)
      return const Center(
        child: Text(
          'No launchable apps found.',
          style: TextStyle(color: _muted),
        ),
      );

    final query = _query.trim().toLowerCase();
    final filtered = query.isEmpty
        ? list
        : list.where((item) {
            final app = item as Map<dynamic, dynamic>;
            final name = app['name']?.toString().toLowerCase() ?? '';
            final package = app['pkg']?.toString().toLowerCase() ?? '';
            return name.contains(query) || package.contains(query);
          }).toList();

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: TextField(
            controller: _searchController,
            onChanged: (value) => setState(() => _query = value),
            textInputAction: TextInputAction.search,
            decoration: InputDecoration(
              hintText: 'Search apps',
              hintStyle: const TextStyle(color: _muted),
              prefixIcon: const Icon(Icons.search, color: _muted),
              suffixIcon: _query.isEmpty
                  ? null
                  : IconButton(
                      tooltip: 'Clear search',
                      onPressed: () {
                        _searchController.clear();
                        setState(() => _query = '');
                      },
                      icon: const Icon(Icons.close, color: _muted),
                    ),
              filled: true,
              fillColor: _surface,
              isDense: true,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide.none,
              ),
            ),
          ),
        ),
        Expanded(
          child: filtered.isEmpty
              ? const Center(
                  child: Text(
                    'No apps match your search.',
                    style: TextStyle(color: _muted),
                  ),
                )
              : ListView.separated(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
                  itemCount: filtered.length,
                  separatorBuilder: (_, __) =>
                      const Divider(height: 1, color: Color(0xFF253047)),
                  itemBuilder: (_, index) {
                    final app = filtered[index] as Map<dynamic, dynamic>;
                    final name = app['name']?.toString() ?? 'Unknown app';
                    final package = app['pkg']?.toString() ?? '';
                    return ListTile(
                      leading: const CircleAvatar(
                        backgroundColor: Color(0xFF1B2940),
                        child: Icon(Icons.apps, color: _cyan),
                      ),
                      title: Text(
                        name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      subtitle: Text(
                        package,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: _muted, fontSize: 12),
                      ),
                      trailing: const Icon(
                        Icons.open_in_new,
                        color: _muted,
                        size: 18,
                      ),
                      onTap: package.isEmpty
                          ? null
                          : () => ch.invokeMethod('openSettings', {
                              'pkg': package,
                            }),
                    );
                  },
                ),
        ),
      ],
    );
  }
}
