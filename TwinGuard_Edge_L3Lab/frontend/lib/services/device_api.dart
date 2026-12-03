import 'dart:convert';

import 'package:http/http.dart' as http;

import 'auth_session.dart';
import 'api_server_config.dart';

String get apiBaseUrl {
  return ApiServerConfig.baseUrl;
}

class DeviceApiException implements Exception {
  final int statusCode;
  final String message;

  const DeviceApiException(this.statusCode, this.message);

  @override
  String toString() => 'API error $statusCode: $message';
}

class NetworkRecord {
  final String id;
  final String name;
  final String? cidr;
  final String? gatewayIp;
  final String? identityKey;
  final DateTime? lastScanAt;
  final String? lastScanInterface;
  final int? lastScanDeviceCount;
  final int? lastScanTargets;
  final String? lastScanStatus;
  final bool connectedNow;

  const NetworkRecord({
    required this.id,
    required this.name,
    this.cidr,
    this.gatewayIp,
    this.identityKey,
    this.lastScanAt,
    this.lastScanInterface,
    this.lastScanDeviceCount,
    this.lastScanTargets,
    this.lastScanStatus,
    this.connectedNow = false,
  });

  factory NetworkRecord.fromJson(Map<String, dynamic> json) {
    return NetworkRecord(
      id: json['id'] as String,
      name: json['name'] as String,
      cidr: json['cidr'] as String?,
      gatewayIp: json['gateway_ip'] as String?,
      identityKey: json['identity_key'] as String?,
      lastScanAt: json['last_scan_at'] == null
          ? null
          : DateTime.parse(json['last_scan_at'] as String),
      lastScanInterface: json['last_scan_interface'] as String?,
      lastScanDeviceCount: json['last_scan_device_count'] as int?,
      lastScanTargets: json['last_scan_targets'] as int?,
      lastScanStatus: json['last_scan_status'] as String?,
      connectedNow: json['connected_now'] as bool? ?? false,
    );
  }
}

class LocalNetworkCandidate {
  final String interfaceName;
  final String? ssid;
  final String ipAddress;
  final String netmask;
  final String cidr;
  final String? macAddress;
  final bool isUp;
  final int hostCount;
  final bool scanEligible;

  const LocalNetworkCandidate({
    required this.interfaceName,
    this.ssid,
    required this.ipAddress,
    required this.netmask,
    required this.cidr,
    this.macAddress,
    required this.isUp,
    required this.hostCount,
    required this.scanEligible,
  });

  String get identityKey {
    final wirelessName = ssid?.trim().toLowerCase();
    if (wirelessName != null && wirelessName.isNotEmpty) {
      return 'wifi|$wirelessName|$cidr';
    }
    final mac = macAddress?.toLowerCase();
    if (mac != null && mac.isNotEmpty) {
      return 'ethernet|$cidr|$mac';
    }
    return 'subnet|$cidr';
  }

  factory LocalNetworkCandidate.fromJson(Map<String, dynamic> json) {
    return LocalNetworkCandidate(
      interfaceName: json['interface_name'] as String,
      ssid: json['ssid'] as String?,
      ipAddress: json['ip_address'] as String,
      netmask: json['netmask'] as String,
      cidr: json['cidr'] as String,
      macAddress: json['mac_address'] as String?,
      isUp: json['is_up'] as bool? ?? false,
      hostCount: json['host_count'] as int? ?? 0,
      scanEligible: json['scan_eligible'] as bool? ?? false,
    );
  }
}

class DiscoveryScanResult {
  final String status;
  final String networkId;
  final String interfaceName;
  final String localIp;
  final String cidr;
  final int targetsScanned;
  final int icmpResponses;
  final int newDevices;
  final int updatedDevices;
  final int reviewRequired;
  final double elapsedSeconds;

  const DiscoveryScanResult({
    required this.status,
    required this.networkId,
    required this.interfaceName,
    required this.localIp,
    required this.cidr,
    required this.targetsScanned,
    required this.icmpResponses,
    required this.newDevices,
    required this.updatedDevices,
    required this.reviewRequired,
    required this.elapsedSeconds,
  });

  factory DiscoveryScanResult.fromJson(Map<String, dynamic> json) {
    return DiscoveryScanResult(
      status: json['status'] as String,
      networkId: json['network_id'] as String,
      interfaceName: json['interface_name'] as String,
      localIp: json['local_ip'] as String,
      cidr: json['cidr'] as String,
      targetsScanned: json['targets_scanned'] as int,
      icmpResponses: json['icmp_responses'] as int,
      newDevices: json['new_devices'] as int,
      updatedDevices: json['updated_devices'] as int,
      reviewRequired: json['review_required'] as int,
      elapsedSeconds: (json['elapsed_seconds'] as num).toDouble(),
    );
  }
}

class DeviceInterfaceRecord {
  final String? ipAddress;
  final String? macAddress;
  final String? interfaceName;
  final bool isPrimary;

  const DeviceInterfaceRecord({
    this.ipAddress,
    this.macAddress,
    this.interfaceName,
    required this.isPrimary,
  });

  factory DeviceInterfaceRecord.fromJson(Map<String, dynamic> json) {
    return DeviceInterfaceRecord(
      ipAddress: json['ip_address'] as String?,
      macAddress: json['mac_address'] as String?,
      interfaceName: json['interface_name'] as String?,
      isPrimary: json['is_primary'] as bool? ?? false,
    );
  }
}

class DeviceRecord {
  final String id;
  final String? networkId;
  final String? hostname;
  final String? vendor;
  final String deviceType;
  final String status;
  final String trustState;
  final DateTime firstSeenAt;
  final DateTime? lastSeenAt;
  final List<DeviceInterfaceRecord> interfaces;

  const DeviceRecord({
    required this.id,
    this.networkId,
    this.hostname,
    this.vendor,
    required this.deviceType,
    required this.status,
    required this.trustState,
    required this.firstSeenAt,
    this.lastSeenAt,
    required this.interfaces,
  });

  factory DeviceRecord.fromJson(Map<String, dynamic> json) {
    final rawInterfaces = json['interfaces'] as List<dynamic>? ?? [];

    return DeviceRecord(
      id: json['id'] as String,
      networkId: json['network_id'] as String?,
      hostname: json['hostname'] as String?,
      vendor: json['vendor'] as String?,
      deviceType: json['device_type'] as String? ?? 'unknown',
      status: json['status'] as String? ?? 'unknown',
      trustState: json['trust_state'] as String? ?? 'untrusted',
      firstSeenAt: DateTime.parse(json['first_seen_at'] as String),
      lastSeenAt: json['last_seen_at'] == null
          ? null
          : DateTime.parse(json['last_seen_at'] as String),
      interfaces: rawInterfaces
          .map(
            (item) =>
                DeviceInterfaceRecord.fromJson(item as Map<String, dynamic>),
          )
          .toList(),
    );
  }
}

class DeviceApiClient {
  final http.Client _client;
  final Duration timeout;

  DeviceApiClient({
    http.Client? client,
    this.timeout = const Duration(seconds: 20),
  }) : _client = client ?? SessionHttpClient();

  Uri _uri(String path, [Map<String, String>? query]) {
    return Uri.parse('$apiBaseUrl$path').replace(queryParameters: query);
  }

  Map<String, String> get _headers => const {
    'Accept': 'application/json',
    'Content-Type': 'application/json',
  };

  dynamic _decode(http.Response response) {
    dynamic data;

    try {
      data = response.body.isEmpty
          ? <String, dynamic>{}
          : jsonDecode(response.body);
    } on FormatException {
      throw DeviceApiException(
        response.statusCode,
        'The server returned invalid JSON.',
      );
    }

    if (response.statusCode < 200 || response.statusCode >= 300) {
      dynamic detail = data is Map ? data['detail'] : null;

      if (detail is Map) {
        detail = detail['message'] ?? detail.toString();
      }

      throw DeviceApiException(
        response.statusCode,
        detail?.toString() ?? 'Request failed.',
      );
    }

    return data;
  }

  Future<List<NetworkRecord>> listNetworks() async {
    final response = await _client
        .get(_uri('/networks'), headers: _headers)
        .timeout(timeout);

    final data = _decode(response) as List<dynamic>;

    return data
        .map((item) => NetworkRecord.fromJson(item as Map<String, dynamic>))
        .toList();
  }

  Future<NetworkRecord> createNetwork({
    required String name,
    required String cidr,
    String? gatewayIp,
  }) async {
    final response = await _client
        .post(
          _uri('/networks'),
          headers: _headers,
          body: jsonEncode({
            'name': name,
            'cidr': cidr,
            'gateway_ip': gatewayIp,
          }),
        )
        .timeout(timeout);
    return NetworkRecord.fromJson(_decode(response) as Map<String, dynamic>);
  }

  Future<NetworkRecord> updateNetwork(
    String id, {
    required String name,
    required String cidr,
    String? gatewayIp,
  }) async {
    final response = await _client
        .patch(
          _uri('/networks/$id'),
          headers: _headers,
          body: jsonEncode({
            'name': name,
            'cidr': cidr,
            'gateway_ip': gatewayIp,
          }),
        )
        .timeout(timeout);
    return NetworkRecord.fromJson(_decode(response) as Map<String, dynamic>);
  }

  Future<void> deleteNetwork(String id) async {
    final response = await _client
        .delete(_uri('/networks/$id'), headers: _headers)
        .timeout(timeout);
    if (response.statusCode != 204) _decode(response);
  }

  Future<List<LocalNetworkCandidate>> listLocalNetworks() async {
    final response = await _client
        .get(_uri('/discovery/local-networks'), headers: _headers)
        .timeout(timeout);

    final data = _decode(response) as List<dynamic>;

    return data
        .map(
          (item) =>
              LocalNetworkCandidate.fromJson(item as Map<String, dynamic>),
        )
        .toList();
  }

  Future<DiscoveryScanResult> scanNetwork({
    required String interfaceName,
  }) async {
    final response = await _client
        .post(
          _uri('/discovery/scan'),
          headers: _headers,
          body: jsonEncode({'interface_name': interfaceName}),
        )
        .timeout(const Duration(seconds: 120));

    return DiscoveryScanResult.fromJson(
      _decode(response) as Map<String, dynamic>,
    );
  }

  Future<List<DeviceRecord>> listDevices({
    String? networkId,
    String? status,
  }) async {
    final query = <String, String>{};

    if (networkId != null) {
      query['network_id'] = networkId;
    }

    if (status != null) {
      query['status'] = status;
    }

    final response = await _client
        .get(_uri('/devices', query.isEmpty ? null : query), headers: _headers)
        .timeout(timeout);

    final data = _decode(response) as List<dynamic>;

    return data
        .map((item) => DeviceRecord.fromJson(item as Map<String, dynamic>))
        .toList();
  }

  Future<ManualDeviceResult> addDeviceByIcmp({
    required String networkId,
    required String ipAddress,
    String? hostname,
    required String deviceType,
  }) async {
    final response = await _client
        .post(
          _uri('/devices/manual'),
          headers: _headers,
          body: jsonEncode({
            'network_id': networkId,
            'ip_address': ipAddress,
            'hostname': hostname,
            'device_type': deviceType,
          }),
        )
        .timeout(timeout);
    return ManualDeviceResult.fromJson(
      _decode(response) as Map<String, dynamic>,
    );
  }

  Future<DeviceRecord> setDeviceTrust(String id, {required bool trusted}) async {
    final response = await _client
        .post(
          _uri('/devices/$id/trust'),
          headers: _headers,
          body: jsonEncode({'trusted': trusted}),
        )
        .timeout(timeout);
    return DeviceRecord.fromJson(_decode(response) as Map<String, dynamic>);
  }

  Future<Map<String, dynamic>> checkMonitoringConnection() async {
    final response = await _client
        .post(_uri('/discovery/connection-check'), headers: _headers)
        .timeout(timeout);

    return Map<String, dynamic>.from(_decode(response) as Map);
  }

  void close() {
    _client.close();
  }
}

class ManualDeviceResult {
  final DeviceRecord device;
  final bool created;
  final bool icmpReachable;
  final String note;

  const ManualDeviceResult({
    required this.device,
    required this.created,
    required this.icmpReachable,
    required this.note,
  });

  factory ManualDeviceResult.fromJson(Map<String, dynamic> json) =>
      ManualDeviceResult(
        device: DeviceRecord.fromJson(
          Map<String, dynamic>.from(json['device'] as Map),
        ),
        created: json['created'] as bool? ?? false,
        icmpReachable: json['icmp_reachable'] as bool? ?? false,
        note: json['note']?.toString() ?? '',
      );
}
