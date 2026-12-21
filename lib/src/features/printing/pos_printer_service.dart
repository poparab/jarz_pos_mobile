import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:dio/dio.dart';
import 'package:flutter/painting.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter/foundation.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:jarz_pos/src/core/printer/classic_printer_channel.dart';
import 'package:hive_flutter/hive_flutter.dart';
import '../../core/constants/timing_config.dart';
import '../../core/constants/storage_keys.dart';
import '../../core/constants/business_constants.dart';
import '../../core/constants/api_endpoints.dart';
import 'package:permission_handler/permission_handler.dart';
import 'printer_compatibility.dart';
import 'printer_status.dart';
import 'receipt/receipt_branding.dart';
import 'receipt/receipt_statement.dart';
import 'receipt/receipt_canvas_renderer.dart';

export 'printable_models.dart';
import 'printable_models.dart';

class PosPrinterService extends ChangeNotifier {
  PosPrinterService({Dio? dio, bool autoInit = true}) : _dio = dio {
    if (autoInit) {
      _init();
    }
  }

  final Dio? _dio;
  static const String _defaultReceiptHeader = 'ORDER RECEIPT';
  static const String _defaultReceiptFooter = 'Thank you for Your Order';
  static const String _defaultReceiptPhone = '01061332266';
  static const String _defaultReceiptWebsite = 'www.orderjarz.com';

  String _receiptHeader = _defaultReceiptHeader;
  String _receiptFooter = _defaultReceiptFooter;
  String _receiptPhone = _defaultReceiptPhone;
  String _receiptWebsite = _defaultReceiptWebsite;
  String _receiptLogo = '';
  bool _receiptConfigLoaded = false;

  static const _prefsBoxName = HiveBoxes.printerPrefs;
  static const _lastPrinterKey = HiveKeys.lastPrinterId;
  static const _lastPrinterTypeKey =
      HiveKeys.lastPrinterType; // 'ble' | 'classic'
  static const _compatibilitySettingsKey =
      HiveKeys.printerCompatibilitySettings;

  Box? _prefsBox;
  // Connection attempts run one at a time. A second caller (the user tapping
  // Connect while a background reconnect is running) used to get an instant
  // `false` from a bare `_connecting` flag and saw "failed"; now it waits for
  // the attempt in flight and then gets its own.
  int _connectsInFlight = 0;
  bool get _connecting => _connectsInFlight > 0;
  Future<void> _connectChain = Future<void>.value();

  // Auto-reconnect after the printer drops (switched off, out of range).
  Timer? _reconnectTimer;
  int _reconnectAttempt = 0;
  static const int _maxReconnectAttempts = 40; // ~20 min of backoff
  bool _autoReconnect = true; // false after the user disconnects by hand
  StreamSubscription<BluetoothConnectionState>? _bleStateSub;
  bool _disposed = false;
  String? _lastError; // human-readable error for UI
  PrinterCompatibilitySettings _compatibilitySettings =
      PrinterCompatibilitySettings.defaults();

  PrinterUnifiedStatus get unifiedStatus {
    if (_connecting) return PrinterUnifiedStatus.connecting;
    if (isConnected) return PrinterUnifiedStatus.connectedBle;
    if (isClassicConnected) return PrinterUnifiedStatus.connectedClassic;
    if (_lastError != null) return PrinterUnifiedStatus.error;
    return PrinterUnifiedStatus.disconnected;
  }

  String? get lastErrorMessage => _lastError;

  bool get useBitmapReceipt => (_prefsBox?.get(HiveKeys.useBitmapReceipt) ?? true) as bool;
  Future<void> setUseBitmapReceipt(bool value) async {
    await _prefsBox?.put(HiveKeys.useBitmapReceipt, value);
    notifyListeners();
  }
  PrinterCompatibilitySettings get compatibilitySettings =>
      _compatibilitySettings;
  void _setError(String? msg) {
    _lastError = msg;
    notifyListeners();
  }

  @override
  void notifyListeners() {
    if (_disposed) return;
    super.notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _reconnectTimer?.cancel();
    _bleStateSub?.cancel();
    try {
      ClassicPrinterChannel.instance.setDisconnectHandler(null);
    } catch (_) {}
    super.dispose();
  }

  Future<bool> _serializeConnect(Future<bool> Function() body) {
    final done = Completer<bool>();
    _connectChain = _connectChain.then((_) async {
      _connectsInFlight++;
      notifyListeners();
      try {
        done.complete(await body());
      } catch (e) {
        debugPrint('[PosPrinterService] connect error: $e');
        done.complete(false);
      } finally {
        _connectsInFlight--;
        notifyListeners();
      }
    });
    return done.future;
  }

  void _onConnected() {
    _autoReconnect = true;
    _reconnectAttempt = 0;
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
  }

  /// Retries the saved printer with backoff (2 s, 4 s, 8 s, 15 s, then every
  /// 30 s) after it dropped, so switching the printer back on is enough —
  /// nobody has to open the printer screen and tap Connect again.
  void _scheduleReconnect() {
    if (_disposed || !_autoReconnect) return;
    if (lastPrinterId == null) return;
    if (isConnected || isClassicConnected) return;
    if (_reconnectTimer?.isActive ?? false) return;
    if (_reconnectAttempt >= _maxReconnectAttempts) return;
    const steps = [2, 4, 8, 15];
    final secs = _reconnectAttempt < steps.length
        ? steps[_reconnectAttempt]
        : 30;
    _reconnectTimer = Timer(Duration(seconds: secs), () async {
      _reconnectTimer = null;
      if (_disposed || !_autoReconnect) return;
      if (isConnected || isClassicConnected) return;
      final ok = await connectLastSaved();
      if (!ok) {
        _reconnectAttempt++;
        _scheduleReconnect();
      }
    });
  }

  void _onClassicLinkLost(String mac) {
    final current = _classicDevice?.mac;
    if (current == null || current.toUpperCase() != mac.toUpperCase()) return;
    if (!_classicConnected) return;
    debugPrint('[PosPrinterService] classic printer link lost ($mac)');
    _classicConnected = false;
    notifyListeners();
    _scheduleReconnect();
  }

  void _onBleLinkLost(BluetoothDevice device) {
    if (_device?.remoteId != device.remoteId) return;
    if (_writeChar == null) return;
    debugPrint('[PosPrinterService] BLE printer link lost (${device.remoteId})');
    _writeChar = null;
    notifyListeners();
    _scheduleReconnect();
  }

  /// Connects the saved printer if nothing is connected. Every print goes
  /// through here, so a printer that was off and is back on just prints.
  Future<bool> _ensureConnected() async {
    if (isConnected || isClassicConnected) return true;
    if (lastPrinterId == null) return false;
    return connectLastSaved();
  }

  // BLE state
  BluetoothDevice? _device;
  BluetoothCharacteristic? _writeChar;

  // Classic (SPP) state via custom MethodChannel
  ClassicBondedDevice? _classicDevice;
  bool _classicConnected = false;
  List<ClassicBondedDevice> _classicBonded = [];
  List<ClassicBondedDevice> get classicBonded => _classicBonded;

  // Pre-rendered ESC/POS bytes for logo (centered)
  Uint8List? _logoEscPos;

  // Scan stream (BLE only)
  final _scanController = StreamController<List<ScanResult>>.broadcast();
  Stream<List<ScanResult>> get scanStream => _scanController.stream;
  bool _isScanning = false;
  Future<void> _printQueue = Future<void>.value();
  bool get isScanning => _isScanning;

  Future<void> startScan({
    Duration timeout = BluetoothTimeouts.defaultScan,
  }) async {
    if (_isScanning) {
      try {
        await FlutterBluePlus.stopScan();
      } catch (_) {}
    }
    await _ensurePermissions();
    final adapter = await FlutterBluePlus.adapterState.first;
    if (adapter != BluetoothAdapterState.on) {
      _scanController.add(const []);
      // Even if adapter off, still attempt to load bonded classic list for visibility
      await _loadClassicBonded();
      return;
    }
    _isScanning = true;
    _scanController.add(const []);
    // Pre-load classic bonded list immediately so UI can show it alongside BLE results
    unawaited(_loadClassicBonded());
    final startedAt = DateTime.now();
    late StreamSubscription<List<ScanResult>> sub;
    sub = FlutterBluePlus.scanResults.listen((r) {
      _scanController.add(List.unmodifiable(r));
      if (r.isNotEmpty) {
        debugPrint(
          '[PosPrinterService] First BLE device(s) after ${DateTime.now().difference(startedAt).inMilliseconds}ms',
        );
      }
    });
    try {
      await FlutterBluePlus.startScan(
        timeout: timeout,
        androidUsesFineLocation: true,
      );
      await Future.delayed(timeout + const Duration(milliseconds: 200));
    } catch (e) {
      debugPrint('[PosPrinterService] startScan error: $e');
    } finally {
      try {
        await FlutterBluePlus.stopScan();
      } catch (_) {}
      await sub.cancel();
      _isScanning = false;
      // Attempt silent reconnect if nothing appeared
      final last = lastPrinterId;
      if (last != null && !isConnected && !isClassicConnected) {
        unawaited(connectLastSaved());
      }
      // Always refresh classic bonded list at end
      await _loadClassicBonded();
    }
  }

  /// Bluetooth Classic (SPP) printing exists only on Android; iPhone has no
  /// public API for it. BLE and everything else stay available on iOS.
  static bool get classicPrintingSupported =>
      kIsWeb || defaultTargetPlatform != TargetPlatform.iOS;

  Future<void> _loadClassicBonded({bool forceNotify = false}) async {
    if (!classicPrintingSupported) return;
    try {
      final list = await ClassicPrinterChannel.instance.getBondedDevices();
      // Only notify if changed or forced
      bool changed = list.length != _classicBonded.length;
      if (!changed) {
        for (int i = 0; i < list.length; i++) {
          if (list[i].mac != _classicBonded[i].mac) {
            changed = true;
            break;
          }
        }
      }
      if (changed) {
        _classicBonded = list;
        notifyListeners();
      } else if (forceNotify) {
        notifyListeners();
      }
    } catch (e) {
      debugPrint('[PosPrinterService] classic list error: $e');
    }
  }

  Future<void> stopScan() async {
    if (_isScanning) {
      try {
        await FlutterBluePlus.stopScan();
      } catch (_) {}
      _isScanning = false;
    }
  }

  Future<bool> connectLastSaved() async {
    final id = lastPrinterId;
    if (id == null) return false;
    if (lastPrinterType == 'classic') {
      return _attemptClassicReconnect(id);
    }
    try {
      final dev = BluetoothDevice.fromId(id);
      return await connect(dev);
    } catch (_) {
      return false;
    }
  }

  Future<bool> connectById(String id) async {
    try {
      final dev = BluetoothDevice.fromId(id);
      return await connect(dev);
    } catch (_) {
      return false;
    }
  }

  Future<Map<String, PermissionStatus>> permissionStatuses() async => {
    'scan': await Permission.bluetoothScan.status,
    'connect': await Permission.bluetoothConnect.status,
    'location': await Permission.location.status,
  };

  Future<void> _ensurePermissions() async {
    if (defaultTargetPlatform != TargetPlatform.android) {
      return;
    }
    final req = <Permission>[];
    if (await Permission.bluetoothScan.status.isDenied) {
      req.add(Permission.bluetoothScan);
    }
    if (await Permission.bluetoothConnect.status.isDenied) {
      req.add(Permission.bluetoothConnect);
    }
    if (await Permission.location.status.isDenied) req.add(Permission.location);
    if (req.isNotEmpty) await req.request();
  }

  Future<void> _init() async {
    try {
      _prefsBox = await Hive.openBox(_prefsBoxName);
      await _loadCompatibilitySettings();
      await _loadReceiptConfig();
      // Prepare logo bytes in background (ignore errors)
      try {
        _logoEscPos = await _prepareLogoEscPos();
      } catch (e) {
        debugPrint('[PosPrinterService] Logo prepare failed: $e');
      }
      try {
        ClassicPrinterChannel.instance.setDisconnectHandler(_onClassicLinkLost);
      } catch (_) {}
      final id = lastPrinterId;
      final type = lastPrinterType;
      if (id != null && id.isNotEmpty) {
        if (type == 'ble') {
          unawaited(_attemptReconnect(BluetoothDevice.fromId(id)));
        } else if (type == 'classic') {
          unawaited(
            _attemptClassicReconnect(id).then((ok) {
              if (!ok) _scheduleReconnect();
            }),
          );
        }
      }
    } catch (_) {}
  }

  Future<void> _loadCompatibilitySettings() async {
    try {
      final raw = _prefsBox?.get(_compatibilitySettingsKey);
      if (raw is String && raw.trim().isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is Map) {
          _compatibilitySettings = PrinterCompatibilitySettings.fromJson(
            Map<String, dynamic>.from(decoded),
          );
        }
      } else if (raw is Map) {
        _compatibilitySettings = PrinterCompatibilitySettings.fromJson(
          Map<String, dynamic>.from(raw),
        );
      }
    } catch (e) {
      debugPrint('[PosPrinterService] Compatibility settings load failed: $e');
      _compatibilitySettings = PrinterCompatibilitySettings.defaults();
    }
  }

  Future<void> updateCompatibilitySettings(
    PrinterCompatibilitySettings settings,
  ) async {
    _compatibilitySettings = settings.normalized();
    try {
      await _prefsBox?.put(
        _compatibilitySettingsKey,
        jsonEncode(_compatibilitySettings.toJson()),
      );
    } catch (_) {}

    try {
      _logoEscPos = await _prepareLogoEscPos();
    } catch (e) {
      debugPrint('[PosPrinterService] Compatibility logo refresh failed: $e');
      _logoEscPos = null;
    }
    notifyListeners();
  }

  Future<void> resetCompatibilitySettings() async {
    await updateCompatibilitySettings(PrinterCompatibilitySettings.defaults());
  }

  String _normalizeOrDefault(String? value, String fallback) {
    final v = (value ?? '')
        .replaceAll(RegExp(r'[\u0000-\u001F\u007F]+'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    return v.isNotEmpty ? v : fallback;
  }

  @visibleForTesting
  Future<Uint8List> buildReceiptBytesForTest(PrintableInvoice inv) =>
      _buildReceipt(inv);

  @visibleForTesting
  Future<Uint8List> buildBatchSheetBytesForTest(PrintableBatchSheet sheet) =>
      _buildBatchSheet(sheet);

  Future<void> _loadReceiptConfig() async {
    if (_receiptConfigLoaded || _dio == null) return;
    try {
      final resp = await _dio.get(ApiEndpoints.getReceiptConfig);
      final message = resp.data['message'];
      if (message is Map) {
        final data = Map<String, dynamic>.from(message);
        _receiptHeader = _normalizeOrDefault(
          data['header']?.toString(),
          _defaultReceiptHeader,
        );
        _receiptFooter = _normalizeOrDefault(
          data['footer']?.toString(),
          _defaultReceiptFooter,
        );
        _receiptPhone = _normalizeOrDefault(
          data['phone']?.toString(),
          _defaultReceiptPhone,
        );
        _receiptWebsite = _normalizeOrDefault(
          data['website']?.toString(),
          _defaultReceiptWebsite,
        );
        _receiptLogo = (data['logo']?.toString() ?? '').trim();
      }
    } catch (e) {
      debugPrint(
        '[PosPrinterService] Receipt config fetch failed, using defaults: $e',
      );
    } finally {
      _receiptConfigLoaded = true;
    }
  }

  /// The shop lines the receipt is printed with, fetched once per session.
  Future<ReceiptBranding> receiptBranding() async {
    await _loadReceiptConfig();
    return ReceiptBranding(
      header: _receiptHeader,
      footer: _receiptFooter,
      phone: _receiptPhone,
      website: _receiptWebsite,
    );
  }

  /// The printed receipt as a PNG, for sharing with the customer.
  ///
  /// Needs no printer: same canvas as [printInvoice]'s bitmap path, encoded
  /// as an image instead of ESC/POS bands.
  Future<Uint8List> renderReceiptPng(PrintableInvoice inv) async {
    await _loadReceiptConfig();
    return ReceiptCanvasRenderer.renderPng(
      inv: inv,
      header: _receiptHeader,
      footer: _receiptFooter,
      phone: _receiptPhone,
      website: _receiptWebsite,
    );
  }

  /// A consolidated statement of several orders as a PNG, for sharing.
  Future<Uint8List> renderStatementPng(PrintableStatement statement) async {
    await _loadReceiptConfig();
    return ReceiptCanvasRenderer.renderStatementPng(
      statement: statement,
      footer: _receiptFooter,
      phone: _receiptPhone,
      website: _receiptWebsite,
    );
  }

  Future<String> buildReceiptPreview(PrintableInvoice inv) async {
    await _loadReceiptConfig();
    final sb = StringBuffer();
    final bool isPaid = inv.outstanding <= 0.0001 && !inv.hasUnsettledCourierTxn;

    sb.writeln(_receiptHeader);
    sb.writeln('');
    sb.writeln('Customer: ${inv.customer}');
    if ((inv.customerPhone ?? '').isNotEmpty) {
      sb.writeln('Phone: ${inv.customerPhone}');
    }
    sb.writeln('Inv No: ${inv.id}');
    if (inv.deliveryDateTime != null) {
      sb.writeln('Delivery: ${inv.deliveryDateTime}');
    }
    if ((inv.customerAddress ?? '').isNotEmpty) {
      sb.writeln('Address: ${inv.customerAddress}');
    }
    sb.writeln('');

    for (final item in inv.items) {
      if (item.showPricing) {
        sb.writeln(
          '${_compactItemLabel(item)} x${_qtyLabel(item.qty)} @ ${_money(item.rate)} = ${_money(item.amount)}',
        );
      } else {
        sb.writeln(_compactItemLabel(item, includeQty: true));
      }
    }
    sb.writeln('');

    final grand = inv.total;
    if (inv.shipping > 0 && inv.shipping <= grand) {
      final subtotal = (grand - inv.shipping).clamp(0.0, grand).toDouble();
      sb.writeln('Subtotal: ${_money(subtotal)}');
      sb.writeln('Shipping: ${_money(inv.shipping)}');
    }
    sb.writeln('Total: ${_money(grand)}');
    sb.writeln(
      'Status: ${isPaid ? InvoiceStatus.paidUpper : InvoiceStatus.unpaidUpper}',
    );
    sb.writeln('');
    sb.writeln(_receiptFooter);
    sb.writeln('Call us $_receiptPhone');
    sb.writeln(_receiptWebsite);
    if (_receiptLogo.isNotEmpty) {
      sb.writeln('Logo: configured');
    }

    return sb.toString().trimRight();
  }

  // A failed reconnect no longer forgets the saved printer: the printer being
  // off when the app starts is the normal case, not a reason to make the user
  // pick it again.
  Future<void> _attemptReconnect(BluetoothDevice device) async {
    final ok = await connect(device);
    if (!ok) _scheduleReconnect();
  }

  Future<bool> _attemptClassicReconnect(String addr) async {
    if (!classicPrintingSupported) return false;
    try {
      final bonded = await ClassicPrinterChannel.instance.getBondedDevices();
      ClassicBondedDevice? found;
      for (final d in bonded) {
        if (d.mac.toUpperCase() == addr.toUpperCase()) {
          found = d;
          break;
        }
      }
      found ??= ClassicBondedDevice(name: _classicDevice?.name ?? '', mac: addr);
      return await connectClassic(found, save: false);
    } catch (e) {
      debugPrint('[PosPrinterService] classic reconnect error: $e');
      return false;
    }
  }

  Future<bool> connect(BluetoothDevice device) =>
      _serializeConnect(() => _connectBle(device));

  Future<bool> _connectBle(BluetoothDevice device) async {
    if (isConnected && _device?.remoteId == device.remoteId) return true;
    await _bleStateSub?.cancel();
    _bleStateSub = null;
    _writeChar = null;
    final previous = _device;
    _device = device;
    try {
      if (previous != null && previous.remoteId != device.remoteId) {
        try {
          await previous.disconnect();
        } catch (_) {}
      }
      // After the printer is power-cycled Android can still hold the old link
      // for ~20 s; connecting on top of it "succeeds" and then service
      // discovery fails. Drop it first.
      if (device.isConnected) {
        try {
          await device.disconnect();
        } catch (_) {}
        await Future.delayed(const Duration(milliseconds: 300));
      }
      await device.connect(
        autoConnect: false,
        license: License.free,
        timeout: BluetoothTimeouts.connect,
      );
      await _discoverWriteCharacteristic(device);
      if (_writeChar != null) {
        try {
          await _prefsBox?.put(_lastPrinterKey, device.remoteId.str);
          await _prefsBox?.put(_lastPrinterTypeKey, 'ble');
        } catch (_) {}
        _bleStateSub = device.connectionState.listen((state) {
          if (state == BluetoothConnectionState.disconnected) {
            _onBleLinkLost(device);
          }
        });
        _onConnected();
        _setError(null);
        return true;
      }
      _setError('BLE printer write characteristic not found');
      try {
        await device.disconnect();
      } catch (_) {}
      return false;
    } catch (e) {
      _writeChar = null;
      try {
        await device.disconnect();
      } catch (_) {}
      _setError('BLE connect failed: $e');
      return false;
    }
  }

  bool get isConnected => _device != null && _writeChar != null;
  bool get isClassicConnected => _classicConnected;
  BluetoothDevice? get selectedDevice => _device;
  ClassicBondedDevice? get classicDevice => _classicDevice;
  String? get lastPrinterId => _prefsBox?.get(_lastPrinterKey) as String?;
  String? get lastPrinterType => _prefsBox?.get(_lastPrinterTypeKey) as String?;

  Future<void> forgetPrinter() async {
    try {
      await _prefsBox?.delete(_lastPrinterKey);
      await _prefsBox?.delete(_lastPrinterTypeKey);
    } catch (_) {}
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    await _bleStateSub?.cancel();
    _bleStateSub = null;
    final dev = _device;
    _device = null;
    _writeChar = null;
    if (dev != null) {
      try {
        await dev.disconnect();
      } catch (_) {}
    }
    await disconnectClassic();
    notifyListeners();
  }

  Future<bool> connectClassic(
    ClassicBondedDevice dev, {
    bool save = true,
  }) =>
      _serializeConnect(() => _connectClassic(dev, save: save));

  Future<bool> _connectClassic(ClassicBondedDevice dev, {required bool save}) async {
    if (_classicConnected &&
        _classicDevice?.mac.toUpperCase() == dev.mac.toUpperCase()) {
      try {
        if (await ClassicPrinterChannel.instance.isConnected()) return true;
      } catch (_) {}
    }
    _classicConnected = false;
    bool ok = false;
    try {
      // The native side closes any stale socket, waits for the stack to let
      // go of it, and tries every socket kind twice; one call is enough here.
      ok = await ClassicPrinterChannel.instance.connect(dev.mac);
    } catch (e) {
      debugPrint('[PosPrinterService] Classic connect error: $e');
    }
    if (!ok) {
      _setError('Failed to connect classic printer');
      return false;
    }
    _classicDevice = dev;
    _classicConnected = true;
    if (save) {
      try {
        await _prefsBox?.put(_lastPrinterKey, dev.mac);
        await _prefsBox?.put(_lastPrinterTypeKey, 'classic');
      } catch (_) {}
    }
    _onConnected();
    _setError(null);
    return true;
  }

  /// Disconnects by hand: also stops the background reconnect until the
  /// next explicit connect or print.
  Future<void> disconnectClassic() async {
    _autoReconnect = false;
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    try {
      await ClassicPrinterChannel.instance.disconnect();
    } catch (_) {}
    _classicConnected = false;
    _classicDevice = null;
    notifyListeners();
  }

  Future<PrintResult> testPrint() async {
    if (!await _ensureConnected()) return PrintResult.disconnected;
    final demo = PrintableInvoice(
      id: 'TEST-0001',
      date: DateTime.now(),
      customer: 'Demo Customer',
      customerAddress: '123 Demo Street, Demo City',
      customerPhone: '01000000000',
      deliveryDateTime: DateTime.now().add(const Duration(hours: 1)),
      total: 120.0,
      paid: 120.0,
      outstanding: 0.0,
      shipping: 0.0,
      items: [
        PrintableInvoiceItem(name: 'Connection Test', qty: 1, rate: 120.0),
      ],
    );
    return printInvoice(demo);
  }

  Future<void> _discoverWriteCharacteristic(BluetoothDevice device) async {
    final services = await device.discoverServices();
    for (final s in services) {
      for (final c in s.characteristics) {
        final p = c.properties;
        if ((p.write || p.writeWithoutResponse) && p.notify) {
          _writeChar = c;
          return;
        }
      }
    }
  }

  Future<PrintResult> printInvoice(PrintableInvoice inv) async {
    if (!await _ensureConnected()) return PrintResult.disconnected;
    return _enqueuePrintJob(() async {
      try {
        await _loadReceiptConfig();
        final useBitmap = (_prefsBox?.get(HiveKeys.useBitmapReceipt) ?? true) as bool;
        final Uint8List bytes;
        if (useBitmap) {
          bytes = await _buildReceiptBitmapV2(inv);
        } else {
          bytes = await _buildReceipt(inv);
        }
        await _writeBytes(bytes);
        _setError(null);
        return PrintResult.success;
      } catch (e) {
        debugPrint('[PosPrinterService] print error: $e');
        _setError('Print failed: $e');
        return PrintResult.failed;
      }
    });
  }

  /// Prints the batch sheet that goes on the bench with a production run.
  ///
  /// Shares the transport and the queue with [printInvoice]; only the bytes
  /// differ.
  Future<PrintResult> printBatchSheet(PrintableBatchSheet sheet) async {
    if (!await _ensureConnected()) return PrintResult.disconnected;
    return _enqueuePrintJob(() async {
      try {
        await _loadReceiptConfig();
        // Always the legacy ESC/POS text path: the canvas renderer lays out an
        // invoice — customer block, money columns, paid/unpaid — and a batch
        // sheet has none of those.
        final bytes = await _buildBatchSheet(sheet);
        await _writeBytes(bytes);
        _setError(null);
        return PrintResult.success;
      } catch (e) {
        debugPrint('[PosPrinterService] batch sheet print error: $e');
        _setError('Print failed: $e');
        return PrintResult.failed;
      }
    });
  }

  /// Raster width of the connected head, in dots, as set in the printer's
  /// compatibility settings. Label jobs centre themselves on it.
  int get rasterWidthDots => _compatibilitySettings.effectiveRasterWidthPx;

  /// Sends bytes another feature built (expiry labels) through the same queue
  /// and transport as receipts, so a label run never interleaves with an
  /// order receipt.
  Future<PrintResult> printRawJob(Uint8List bytes) async {
    if (!await _ensureConnected()) return PrintResult.disconnected;
    return _enqueuePrintJob(() async {
      try {
        await _writeBytes(bytes);
        _setError(null);
        return PrintResult.success;
      } catch (e) {
        debugPrint('[PosPrinterService] raw job print error: $e');
        _setError('Print failed: $e');
        return PrintResult.failed;
      }
    });
  }

  /// Ships a finished byte stream over whichever transport is connected.
  ///
  /// Chunk sizes and inter-chunk delays are properties of the link, not of the
  /// document, so this lives once rather than being copied per document type —
  /// a second copy is how one of them ends up missing the raster tail delay and
  /// truncating long prints on classic printers only.
  Future<void> _writeBytes(Uint8List bytes) async {
    try {
      await _writeBytesOnce(bytes);
    } catch (e) {
      // The link was dead (printer switched off and back on since the last
      // job). Reconnect once and resend instead of failing the print.
      debugPrint('[PosPrinterService] write failed, reconnecting: $e');
      if (isClassicConnected) _classicConnected = false;
      if (isConnected) _writeChar = null;
      notifyListeners();
      if (!await connectLastSaved()) rethrow;
      await _writeBytesOnce(bytes);
    }
  }

  Future<void> _writeBytesOnce(Uint8List bytes) async {
    if (isConnected) {
      final bleChunk = _compatibilitySettings.bleChunkSize;
      final bleChunkDelay = _compatibilitySettings.bleChunkDelayMs;
      for (int o = 0; o < bytes.length; o += bleChunk) {
        final part = bytes.sublist(o, (o + bleChunk).clamp(0, bytes.length));
        await _writeChar!.write(part, withoutResponse: true);
        if (bleChunkDelay > 0) {
          await Future.delayed(Duration(milliseconds: bleChunkDelay));
        }
      }
      return;
    }

    if (isClassicConnected) {
      final hasRaster =
          _countByteSequence(bytes, const [0x1D, 0x76, 0x30, 0x00]) > 0;
      final ok = await ClassicPrinterChannel.instance.writeJob(
        bytes,
        chunkSize: _compatibilitySettings.classicChunkSize,
        chunkDelayMs: _compatibilitySettings.classicChunkDelayMs,
        tailDelayMs:
            hasRaster ? _compatibilitySettings.classicTailDelayMs : 250,
      );
      if (!ok) {
        throw Exception('Classic printer write job failed');
      }
      return;
    }
    throw Exception('No printer connected');
  }

  /// Build receipt using the new canvas-based bitmap renderer (Approach C).
  /// Falls back to legacy [_buildReceipt] on error.
  Future<Uint8List> _buildReceiptBitmapV2(PrintableInvoice inv) async {
    try {
      return await ReceiptCanvasRenderer.render(
        inv: inv,
        header: _receiptHeader,
        footer: _receiptFooter,
        phone: _receiptPhone,
        website: _receiptWebsite,
        printLogo: _compatibilitySettings.printLogo,
      );
    } catch (e) {
      debugPrint('[PosPrinterService] _buildReceiptBitmapV2 error: $e — falling back to V1');
      return _buildReceipt(inv);
    }
  }

  Future<Uint8List> _buildReceipt(PrintableInvoice inv) async {
    final b = BytesBuilder();
    final compat = _compatibilitySettings;
    void esc(List<int> c) => b.add(Uint8List.fromList(c));
    Future<void> text(
      String s, {
      bool bold = false,
      bool center = false,
      bool big = false,
      String? fontFamily,
      double? fontSize,
    }) async {
      if (compat.shouldRasterizeText(
        s,
        fontFamily: fontFamily,
        fontSize: fontSize,
      )) {
        final fs = fontSize ?? (big ? 28.0 : 18.0);
        await _addRasterText(
          b,
          s,
          bold: bold,
          center: center,
          fontSize: fs,
          fontFamily: fontFamily,
        );
        return;
      }
      final printable = _normalizeEscPosText(s);
      if (printable.isEmpty) return;
      esc([0x1C, 0x2E]); // Ensure CJK mode stays cancelled
      esc([0x1B, 0x4D, 0x00]); // Font A (wider, fills paper width)
      int mode = 0;
      if (bold) mode |= 0x08;
      if (big) mode |= 0x10; // double-height
      esc([0x1B, 0x21, mode]);
      esc([0x1B, 0x61, center ? 0x01 : 0x00]);
      b.add(latin1.encode(printable));
      esc([0x0A]);
      if (big) esc([0x1B, 0x21, 0x00]); // reset mode after big text
    }

    void feed(int n) => esc([0x1B, 0x64, n.clamp(0, 255)]);
    final lineChars = compat.lineChars;
    Future<void> hr() async {
      await text('-' * lineChars);
    }

    // Removed invoice date display; eliminate unused date helpers.
    String shortInv(String full) {
      if (full.length <= 5) return full;
      // Keep only last 5 digits/characters; strip non-alphanumerics at end if any
      final cleaned = full.replaceAll(RegExp(r'[^A-Za-z0-9]'), '');
      if (cleaned.length <= 5) return cleaned;
      return cleaned.substring(cleaned.length - 5);
    }

    String amPm(DateTime t) {
      final h = t.hour % 12 == 0 ? 12 : t.hour % 12;
      final m = t.minute.toString().padLeft(2, '0');
      final p = t.hour < 12 ? 'AM' : 'PM';
      return '$h:$m $p';
    }

    String formatDeliveryRange(
      DateTime start, {
      Duration slot = const Duration(hours: 1),
    }) {
      final end = start.add(slot);
      final day = start.day.toString().padLeft(2, '0');
      final month = start.month.toString().padLeft(2, '0');
      return '$day-$month from ${amPm(start)} to ${amPm(end)}';
    }

    List<String> wrapColumn(String label, String value, int maxWidth) {
      final prefix = label.isNotEmpty ? '$label: ' : '';
      final full = (prefix + value).trim();
      if (full.isEmpty) return [];
      final words = full.split(RegExp(r'\s+'));
      final lines = <String>[];
      var cur = StringBuffer();
      for (final w in words) {
        if (cur.isEmpty) {
          cur.write(w);
          continue;
        }
        if (cur.length + 1 + w.length > maxWidth) {
          lines.add(cur.toString());
          cur = StringBuffer(w);
        } else {
          cur.write(' ');
          cur.write(w);
        }
      }
      if (cur.isNotEmpty) lines.add(cur.toString());
      return lines;
    }

    // Reset printer to a known state to avoid stray characters or misalignment
    esc([0x1B, 0x40]);
    // Cancel Chinese/Kanji double-byte character mode (FS .)
    // Many thermal printers ship with CJK mode enabled by default, causing
    // ASCII bytes to be interpreted as double-byte CJK character codes → garbled output.
    esc([0x1C, 0x2E]);
    // Set left margin to 0 (GS L nL nH) — eliminate any default left margin
    esc([0x1D, 0x4C, 0x00, 0x00]);
    // Set print area width from the selected paper size.
    esc([
      0x1D,
      0x57,
      compat.paperWidthDots & 0xFF,
      (compat.paperWidthDots >> 8) & 0xFF,
    ]);
    // Set right-side character spacing to 0 (ESC SP n)
    esc([0x1B, 0x20, 0x00]);
    // Select single-byte character code table.
    esc([0x1B, 0x74, compat.codeTable]);
    // Use Font A globally (wider, fills paper width)
    esc([0x1B, 0x4D, 0x00]);
    // HEADER ---------------------------------------------------------
    if (_logoEscPos != null) {
      esc([0x1B, 0x61, 0x01]); // center
      b.add(_logoEscPos!);
      esc([0x1B, 0x61, 0x00]); // left
    }
    await text(
      _receiptHeader,
      bold: true,
      center: true,
      fontFamily: 'DMSerifDisplay',
      big: true,
    );
    // Build two vertical columns of fields for 80mm (wider) printers
    // Left column logical order: Customer, Phone, Delivery
    // Right column: Invoice No, Invoice Date, Address (first line)
    // Address now printed fully after the two-column section (left aligned), so we don't include it in columns.
    final addressLines = (inv.customerAddress ?? '')
        .split(RegExp(r'[\n,]+'))
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();
    // Column wrapping with independent line counts; each column keeps its own continuation lines.
    // Define max character widths for Font A 48-char line width.
    const leftWidthChars = 24;
    const rightWidthChars = 24;
    // Build raw logical entries first.
    final leftEntries = <MapEntry<String, String>>[];
    leftEntries.add(MapEntry('Customer', inv.customer));
    if ((inv.customerPhone ?? '').isNotEmpty) {
      leftEntries.add(MapEntry('Phone', inv.customerPhone!));
    }
    // Delivery time will be rendered as its own full-width line after the columns, so omit from columns.
    final rightEntries = <MapEntry<String, String>>[];
    rightEntries.add(MapEntry('Order No', inv.orderNo ?? shortInv(inv.id)));
    final leftLines = <List<String>>[];
    for (final e in leftEntries) {
      leftLines.add(wrapColumn(e.key, e.value, leftWidthChars));
    }
    final rightLines = <List<String>>[];
    for (final e in rightEntries) {
      rightLines.add(wrapColumn(e.key, e.value, rightWidthChars));
    }
    int visualRows = 0;
    final flatLeft = <String>[];
    for (final segs in leftLines) {
      flatLeft.addAll(segs);
    }
    final flatRight = <String>[];
    for (final segs in rightLines) {
      flatRight.addAll(segs);
    }
    visualRows = flatLeft.length > flatRight.length
        ? flatLeft.length
        : flatRight.length;
    for (int i = 0; i < visualRows; i++) {
      final lVal = i < flatLeft.length ? flatLeft[i] : '';
      final rVal = i < flatRight.length ? flatRight[i] : '';
      await _twoColRow(b, lLabel: '', lValue: lVal, rLabel: '', rValue: rVal);
    }
    // Delivery full-width line if present
    if (inv.deliveryDateTime != null) {
      await text('Delivery: ${formatDeliveryRange(inv.deliveryDateTime!)}');
    }
    // Address block — slightly larger font for readability
    if (addressLines.isNotEmpty) {
      for (final line in addressLines) {
        await text(line, fontSize: 20);
      }
    }
    // Territory prints after the address block in the paper samples.
    if ((inv.territory ?? '').isNotEmpty) {
      await text(inv.territory!, bold: true);
    }
    await hr();

    // BODY -----------------------------------------------------------
    // Column widths in characters (Font A). Names are wrapped, never truncated.
    // Total = 48 chars to fill full 80mm paper width.
    const nameW = 24;
    const qtyW = 4;
    const rateW = 8;
    const amtW = 12;

    List<String> wrapFixed(String s, int width) {
      if (s.isEmpty) return [''];
      final words = s.split(RegExp(r'\s+'));
      final lines = <String>[];
      var cur = StringBuffer();
      for (final w in words) {
        if (cur.isEmpty) {
          cur.write(w);
          continue;
        }
        if (cur.length + 1 + w.length > width) {
          lines.add(cur.toString());
          cur = StringBuffer(w);
        } else {
          cur.write(' ');
          cur.write(w);
        }
      }
      if (cur.isNotEmpty) lines.add(cur.toString());
      // If any word is longer than width (no spaces), hard-wrap it
      final fixed = <String>[];
      for (final line in lines) {
        if (line.length <= width) {
          fixed.add(line);
        } else {
          for (int i = 0; i < line.length; i += width) {
            fixed.add(line.substring(i, (i + width).clamp(0, line.length)));
          }
        }
      }
      return fixed.isEmpty ? [''] : fixed;
    }

    String pad(String s, int w, {bool right = false}) {
      if (s.length > w) return s.substring(0, w);
      return right ? s.padLeft(w) : s.padRight(w);
    }

    List<String> col4Rows(String name, String qty, String rate, String amt) {
      final nameLines = wrapFixed(name, nameW);
      final rows = <String>[];
      final totalRows = nameLines.length;
      for (int i = 0; i < totalRows; i++) {
        final n = pad(nameLines[i], nameW);
        final q = i == 0 ? pad(qty, qtyW, right: true) : ' '.padLeft(qtyW);
        final r = i == 0 ? pad(rate, rateW, right: true) : ' '.padLeft(rateW);
        final a = i == 0 ? pad(amt, amtW, right: true) : ' '.padLeft(amtW);
        rows.add('$n$q$r$a');
      }
      return rows;
    }

    // Header
    for (final line in col4Rows('Item', 'Qty', 'Rate', 'Amt')) {
      await text(line, bold: false);
    }
    await hr();
    // Items
    for (int idx = 0; idx < inv.items.length; idx++) {
      final it = inv.items[idx];
      if (!it.showPricing) {
        final lines = wrapFixed(
          _compactItemLabel(it, includeQty: true),
          lineChars,
        );
        for (final line in lines) {
          await text(line, bold: it.bold);
        }
        continue;
      }

      final rows = col4Rows(
        _compactItemLabel(it),
        _qtyLabel(it.qty),
        _money(it.rate),
        _money(it.amount),
      );
      for (final line in rows) {
        await text(line, bold: it.bold);
      }
    }
    // Spacing before totals
    // Totals section: inv.total is authoritative grand total (already includes shipping income).
    // If shipping income > 0, show Subtotal = grand_total - shipping, then Shipping, then Total = grand_total.
    final grand = inv.total;
    feed(2); // spacing before totals
    if (inv.shipping > 0 && inv.shipping <= grand) {
      final double subtotal = (grand - inv.shipping).clamp(0, grand);
      await text(_labelVal('Subtotal', _money(subtotal)));
      await text(_labelVal('Shipping', _money(inv.shipping)));
      feed(1);
      await text(_labelVal('Total', _money(grand)), bold: true, big: true);
    } else {
      await text(_labelVal('Total', _money(grand)), bold: true, big: true);
    }
    final statusPaid = inv.outstanding <= 0.0001 && !inv.hasUnsettledCourierTxn;
    await text(
      _labelVal(
        'Status',
        statusPaid ? InvoiceStatus.paidUpper : InvoiceStatus.unpaidUpper,
      ),
    );
    // Status is enough separation from footer; skip extra divider for compact receipt.

    // FOOTER ---------------------------------------------------------
    // Plain ASCII footers are safer as native ESC/POS text here; some printers
    // corrupt the trailing footer block when it is forced through raster text.
    await text(_receiptFooter, center: true, bold: true);
    await text('Call us $_receiptPhone', center: true);
    await text(_receiptWebsite, center: true);
    // Add two cut guide lines so user can manually cut at the marked area
    // Single guide line and a short feed keeps output compact while preserving cut space.
    await hr();
    feed(3);
    esc([0x1D, 0x56, 0x42, 0x00]); // cut
    return b.toBytes();
  }

  /// The batch sheet, as ESC/POS text.
  ///
  /// Mirrors [_buildReceipt]'s escape/rasterize conventions so a printer that
  /// needs Arabic rasterized gets it here too, but carries none of the invoice
  /// layout: what to make, how much, what it takes, and who started it.
  Future<Uint8List> _buildBatchSheet(PrintableBatchSheet sheet) async {
    final b = BytesBuilder();
    final compat = _compatibilitySettings;
    void esc(List<int> c) => b.add(Uint8List.fromList(c));

    Future<void> text(
      String s, {
      bool bold = false,
      bool center = false,
      bool big = false,
      double? fontSize,
    }) async {
      if (compat.shouldRasterizeText(s, fontSize: fontSize)) {
        await _addRasterText(
          b,
          s,
          bold: bold,
          center: center,
          fontSize: fontSize ?? (big ? 28.0 : 18.0),
        );
        return;
      }
      final printable = _normalizeEscPosText(s);
      if (printable.isEmpty) return;
      esc([0x1C, 0x2E]); // Cancel CJK mode
      esc([0x1B, 0x4D, 0x00]); // Font A
      int mode = 0;
      if (bold) mode |= 0x08;
      if (big) mode |= 0x10;
      esc([0x1B, 0x21, mode]);
      esc([0x1B, 0x61, center ? 0x01 : 0x00]);
      b.add(latin1.encode(printable));
      esc([0x0A]);
      if (big) esc([0x1B, 0x21, 0x00]);
    }

    void feed(int n) => esc([0x1B, 0x64, n.clamp(0, 255)]);
    final lineChars = compat.lineChars;
    Future<void> hr() => text('-' * lineChars);

    String two(int v) => v.toString().padLeft(2, '0');
    String stamp(DateTime t) =>
        '${t.year}-${two(t.month)}-${two(t.day)} ${two(t.hour)}:${two(t.minute)}';

    // Reset to a known state, same preamble as the receipt path.
    esc([0x1B, 0x40]);
    esc([0x1C, 0x2E]);
    esc([0x1D, 0x4C, 0x00, 0x00]);
    esc([
      0x1D,
      0x57,
      compat.paperWidthDots & 0xFF,
      (compat.paperWidthDots >> 8) & 0xFF,
    ]);
    esc([0x1B, 0x20, 0x00]);
    esc([0x1B, 0x74, compat.codeTable]);
    esc([0x1B, 0x4D, 0x00]);

    await text('BATCH SHEET', bold: true, center: true, big: true);
    await hr();
    await text(sheet.itemName, bold: true, fontSize: 20);
    if (sheet.itemCode.isNotEmpty) await text(sheet.itemCode);
    await text(
      _labelVal('Qty', '${_qtyLabel(sheet.plannedQty)} ${sheet.uom}'.trim()),
      bold: true,
    );
    await text(_labelVal('Work Order', sheet.workOrder));
    if ((sheet.bom ?? '').isNotEmpty) {
      await text(_labelVal('BOM', sheet.bom!));
    }
    if (sheet.startedAt != null) {
      await text(_labelVal('Started', stamp(sheet.startedAt!)));
    }
    if ((sheet.startedBy ?? '').isNotEmpty) {
      await text(_labelVal('By', sheet.startedBy!));
    }
    if ((sheet.sopVersion ?? '').isNotEmpty) {
      await text(_labelVal('SOP', sheet.sopVersion!));
    }

    if (sheet.components.isNotEmpty) {
      await hr();
      await text('MATERIALS', bold: true);
      for (final component in sheet.components) {
        await text(
          _labelVal(
            component.name,
            '${_qtyLabel(component.qty)} ${component.uom}'.trim(),
          ),
        );
      }
    }

    if ((sheet.notes ?? '').isNotEmpty) {
      await hr();
      await text(sheet.notes!);
    }

    await hr();
    // Blank lines the operator writes the actual output into. The number that
    // matters is recorded on paper at the bench and typed in afterwards, not
    // remembered.
    await text(_labelVal('Actual produced', '________'));
    await text(_labelVal('Scrap / waste', '________'));
    feed(3);
    esc([0x1D, 0x56, 0x42, 0x00]); // cut
    return b.toBytes();
  }

  String _money(double v) => v.toStringAsFixed(2);
  String _normalizeEscPosText(String s) {
    return s
        .replaceAll(RegExp(r'[^\x20-\x7E]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  String _qtyLabel(double qty) {
    if ((qty - qty.round()).abs() < 0.0001) {
      return qty.round().toString();
    }
    return qty
        .toStringAsFixed(2)
        .replaceFirst(RegExp(r'0+$'), '')
        .replaceFirst(RegExp(r'\.$'), '');
  }

  String _compactItemLabel(
    PrintableInvoiceItem item, {
    bool includeQty = false,
  }) {
    final indent = '  ' * item.indentLevel;
    final bullet = item.indentLevel > 0 ? '- ' : '';
    final qtySuffix = includeQty && item.qty > 1.0001
        ? ' x${_qtyLabel(item.qty)}'
        : '';
    return '$indent$bullet${item.name}$qtySuffix'.trimRight();
  }

  String _labelVal(String l, String v) {
    const ml = 30;
    const totalW = 48;
    final x = l.length > ml ? l.substring(0, ml) : l;
    final left = x.padRight(totalW - v.length);
    return '$left$v';
  }

  Future<T> _enqueuePrintJob<T>(Future<T> Function() job) {
    final completer = Completer<T>();
    _printQueue = _printQueue.then((_) async {
      try {
        completer.complete(await job());
      } catch (e, stackTrace) {
        completer.completeError(e, stackTrace);
      }
    });
    return completer.future;
  }

  int _countByteSequence(Uint8List bytes, List<int> sequence) {
    if (sequence.isEmpty || sequence.length > bytes.length) {
      return 0;
    }

    var count = 0;
    for (var start = 0; start <= bytes.length - sequence.length; start++) {
      var matched = true;
      for (var offset = 0; offset < sequence.length; offset++) {
        if (bytes[start + offset] != sequence[offset]) {
          matched = false;
          break;
        }
      }
      if (matched) {
        count++;
      }
    }
    return count;
  }

  // Removed legacy _kv and _wrap helpers (now unused after two-column redesign).

  Future<Uint8List?> _prepareLogoEscPos() async {
    try {
      if (!_compatibilitySettings.printLogo) {
        return null;
      }
      final data = await rootBundle.load('assets/images/logo.png');
      final codec = await ui.instantiateImageCodec(data.buffer.asUint8List());
      final frame = await codec.getNextFrame();
      final img = frame.image;
      final canvasW = _compatibilitySettings.effectiveRasterWidthPx;
      final logoTargetW = _compatibilitySettings.effectiveLogoWidthPx;
      final scale = logoTargetW / img.width;
      final targetH = (img.height * scale).round();
      final recorder = ui.PictureRecorder();
      final canvas = ui.Canvas(recorder);
      final paint = ui.Paint();
      // White background to avoid black where logo has transparency
      final bg = ui.Paint()..color = const ui.Color(0xFFFFFFFF);
      canvas.drawRect(
        ui.Rect.fromLTWH(0, 0, canvasW.toDouble(), targetH.toDouble()),
        bg,
      );
      // Center horizontally on the wider canvas
      final padLeft = ((canvasW - logoTargetW) / 2)
          .clamp(0, canvasW.toDouble())
          .toDouble();
      canvas.translate(padLeft, 0.0);
      canvas.scale(scale);
      canvas.drawImage(img, const ui.Offset(0, 0), paint);
      final picture = recorder.endRecording();
      final resized = await picture.toImage(canvasW, targetH);
      final byteData = await resized.toByteData(
        format: ui.ImageByteFormat.rawRgba,
      );
      if (byteData == null) return null;
      final rgba = byteData.buffer.asUint8List();
      // Convert to 1bpp monochrome (threshold)
      final bytesPerRow = (canvasW + 7) >> 3;
      final out = Uint8List(bytesPerRow * targetH);
      int o = 0;
      for (int y = 0; y < targetH; y++) {
        int bit = 0;
        int cur = 0;
        for (int x = 0; x < canvasW; x++) {
          final idx = (y * canvasW + x) * 4;
          final r = rgba[idx];
          final g = rgba[idx + 1];
          final b = rgba[idx + 2];
          final lum = (0.299 * r + 0.587 * g + 0.114 * b).round();
          final black =
              lum < 200; // slightly higher threshold to keep background white
          cur = (cur << 1) | (black ? 1 : 0);
          bit++;
          if (bit == 8) {
            out[o++] = cur;
            bit = 0;
            cur = 0;
          }
        }
        if (bit != 0) {
          cur <<= (8 - bit);
          out[o++] = cur;
        }
      }
      // ESC/POS raster format: GS v 0 m xL xH yL yH data
      final xL = bytesPerRow & 0xFF;
      final xH = (bytesPerRow >> 8) & 0xFF;
      final yL = targetH & 0xFF;
      final yH = (targetH >> 8) & 0xFF;
      final hdr = Uint8List.fromList([0x1D, 0x76, 0x30, 0x00, xL, xH, yL, yH]);
      final bb = BytesBuilder();
      bb.add(hdr);
      bb.add(out);
      bb.add([0x0A]);
      return bb.toBytes();
    } catch (e) {
      debugPrint('[PosPrinterService] _prepareLogoEscPos error: $e');
      return null;
    }
  }

  Future<void> _addRasterText(
    BytesBuilder b,
    String s, {
    bool bold = false,
    bool center = false,
    double fontSize = 18,
    String? fontFamily,
  }) async {
    final targetW = _compatibilitySettings.effectiveRasterWidthPx;
    // Prepare text painter
    final hasArabic = RegExp(r'[\u0600-\u06FF]').hasMatch(s);
    // Font selection: explicit fontFamily > Tajawal for Arabic > Inter for content
    final effectiveFamily = fontFamily ?? (hasArabic ? 'Tajawal' : 'Inter');
    final fallbacks = hasArabic
        ? const ['Tajawal', 'Noto Naskh Arabic', 'Inter', 'Roboto']
        : const ['Inter', 'Tajawal', 'Roboto'];
    final tp = TextPainter(
      text: TextSpan(
        text: s,
        style: TextStyle(
          color: const ui.Color(0xFF000000),
          fontSize: fontSize,
          fontWeight: bold ? FontWeight.w700 : FontWeight.w400,
          fontFamily: effectiveFamily,
          fontFamilyFallback: fallbacks,
        ),
      ),
      textDirection: hasArabic ? ui.TextDirection.rtl : ui.TextDirection.ltr,
      textAlign: center ? TextAlign.center : TextAlign.start,
      maxLines: 4,
    );
    tp.layout(maxWidth: targetW.toDouble());
    final height = tp.height.ceil().clamp(1, 512); // cap line height for safety
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder);
    // white bg
    final bg = ui.Paint()..color = const ui.Color(0xFFFFFFFF);
    canvas.drawRect(
      ui.Rect.fromLTWH(0, 0, targetW.toDouble(), height.toDouble()),
      bg,
    );
    // Center horizontally: TextPainter.textAlign only affects multi-line wrapping,
    // so we manually offset single-line text to center it on the raster image.
    final paintX = center
        ? ((targetW - tp.width) / 2).clamp(0.0, targetW.toDouble())
        : 0.0;
    tp.paint(canvas, ui.Offset(paintX, 0));
    final picture = recorder.endRecording();
    final img = await picture.toImage(targetW, height);
    final bd = await img.toByteData(format: ui.ImageByteFormat.rawRgba);
    if (bd == null) return;
    final rgba = bd.buffer.asUint8List();
    final bytesPerRow = (targetW + 7) >> 3;
    final out = Uint8List(bytesPerRow * height);
    int o = 0;
    for (int y = 0; y < height; y++) {
      int bit = 0;
      int cur = 0;
      for (int x = 0; x < targetW; x++) {
        final idx = (y * targetW + x) * 4;
        final r = rgba[idx];
        final g = rgba[idx + 1];
        final b2 = rgba[idx + 2];
        final lum = (0.299 * r + 0.587 * g + 0.114 * b2).round();
        final black = lum < 200;
        cur = (cur << 1) | (black ? 1 : 0);
        bit++;
        if (bit == 8) {
          out[o++] = cur;
          bit = 0;
          cur = 0;
        }
      }
      if (bit != 0) {
        cur <<= (8 - bit);
        out[o++] = cur;
      }
    }
    final xL = bytesPerRow & 0xFF;
    final xH = (bytesPerRow >> 8) & 0xFF;
    final yL = height & 0xFF;
    final yH = (height >> 8) & 0xFF;
    final hdr = Uint8List.fromList([0x1D, 0x76, 0x30, 0x00, xL, xH, yL, yH]);
    b.add(hdr);
    b.add(out);
    b.add([0x0A]);
  }

  Future<void> _twoColRow(
    BytesBuilder b, {
    required String lLabel,
    required String lValue,
    required String rLabel,
    required String rValue,
  }) async {
    // Here labels are already integrated into value lines (we passed empty labels in wrapped mode). Keep backwards compatibility.
    final left = (lLabel.isNotEmpty ? '$lLabel: ' : '') + lValue;
    final right = (rLabel.isNotEmpty ? '$rLabel: ' : '') + rValue;
    final combined = left + right;
    final hasNonAscii = RegExp(r'[^\x00-\x7F]').hasMatch(combined);
    final needsSanitization = RegExp(r'[^\x20-\x7E]').hasMatch(combined);
    const leftWidth = 24;
    const rightWidth = 24;
    String pad(String s, int w) {
      return s.length > w ? s.substring(0, w) : s.padRight(w);
    }

    if (!hasNonAscii || !_compatibilitySettings.rasterizeArabicText) {
      final line =
          pad(
            (needsSanitization ? _normalizeEscPosText(left) : left).trimRight(),
            leftWidth,
          ) +
          pad(
            (needsSanitization ? _normalizeEscPosText(right) : right)
                .trimRight(),
            rightWidth,
          );
      b.add(
        Uint8List.fromList([0x1C, 0x2E]),
      ); // Ensure CJK mode stays cancelled
      b.add(Uint8List.fromList([0x1B, 0x4D, 0x00])); // Font A
      b.add(Uint8List.fromList([0x1B, 0x21, 0x00]));
      b.add(Uint8List.fromList([0x1B, 0x61, 0x00]));
      b.add(latin1.encode(line));
      b.add([0x0A]);
    } else {
      // Fallback to raster for mixed or non-ASCII content.
      final separator = '   ';
      final line = left.isEmpty
          ? right
          : (right.isEmpty ? left : left + separator + right);
      await _addRasterText(b, line, bold: false, center: false);
    }
  }
}

enum PrintResult { success, disconnected, failed }
