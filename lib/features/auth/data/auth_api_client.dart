import 'dart:convert';
import 'package:http/http.dart' as http;

class AuthApiClient {
  AuthApiClient(this._baseUrl);

  final String _baseUrl;
  String? _token;

  String? get token => _token;

  Map<String, String> get _headers => {
    'Content-Type': 'application/json',
    if (_token != null) 'Authorization': 'Bearer $_token',
  };

  /// Register a new user. Returns user data or throws.
  Future<Map<String, dynamic>> register({
    required String email,
    required String password,
    String? displayName,
    String? city,
    String? role,
  }) async {
    final response = await http.post(
      Uri.parse('$_baseUrl/api/auth/register'),
      headers: _headers,
      body: jsonEncode({
        'email': email,
        'password': password,
        'display_name': displayName ?? '',
        if (city != null && city.isNotEmpty) 'city': city,
        if (role != null && role.isNotEmpty) 'role': role,
      }),
    );

    final data = jsonDecode(response.body) as Map<String, dynamic>;
    if (response.statusCode == 201) {
      _token = data['token'] as String;
      return data['user'] as Map<String, dynamic>;
    }
    throw Exception(data['error'] ?? 'Pendaftaran gagal.');
  }

  /// Login with email and password. Returns user data or throws.
  Future<Map<String, dynamic>> login({
    required String email,
    required String password,
  }) async {
    final response = await http.post(
      Uri.parse('$_baseUrl/api/auth/login'),
      headers: _headers,
      body: jsonEncode({
        'email': email,
        'password': password,
      }),
    );

    final data = jsonDecode(response.body) as Map<String, dynamic>;
    if (response.statusCode == 200) {
      _token = data['token'] as String;
      return data['user'] as Map<String, dynamic>;
    }
    throw Exception(data['error'] ?? 'Login gagal.');
  }

  Future<void> requestPasswordReset(String email) =>
      _resetPassword('password-reset', {'email': email}, 202);

  Future<void> confirmPasswordReset(String token, String password) =>
      _resetPassword('password-reset/confirm', {
        'token': token,
        'password': password,
      }, 200);

  Future<void> _resetPassword(
    String path,
    Map<String, String> body,
    int expectedStatus,
  ) async {
    final response = await http.post(
      Uri.parse('$_baseUrl/api/auth/$path'),
      headers: _headers,
      body: jsonEncode(body),
    ).timeout(const Duration(seconds: 20));
    final data = jsonDecode(utf8.decode(response.bodyBytes)) as Map;
    if (response.statusCode != expectedStatus || data['success'] != true) {
      throw Exception(data['error'] ?? 'Pemulihan akun gagal. Coba lagi.');
    }
  }

  /// Get current user info using stored token.
  Future<Map<String, dynamic>?> me() async {
    if (_token == null) return null;
    final response = await http.get(
      Uri.parse('$_baseUrl/api/auth/me'),
      headers: _headers,
    );

    if (response.statusCode == 200) {
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      return data['user'] as Map<String, dynamic>;
    }
    return null;
  }

  /// Fetch full sync data from PostgreSQL database via API.
  Future<Map<String, dynamic>?> fetchSync() async {
    try {
      final response = await http.get(
        Uri.parse('$_baseUrl/api/sync'),
        headers: _headers,
      );
      if (response.statusCode == 200) {
        return jsonDecode(response.body) as Map<String, dynamic>;
      }
    } catch (_) {
      // Backend unavailable; fallback to offline cache/catalog
    }
    return null;
  }

  /// Create a new activity (Room or Event) in PostgreSQL database.
  Future<String?> createActivity(Map<String, dynamic> activityData) async {
    try {
      final response = await http.post(
        Uri.parse('$_baseUrl/api/activities'),
        headers: _headers,
        body: jsonEncode(activityData),
      );
      if (response.statusCode == 201) {
        final data = jsonDecode(response.body) as Map<String, dynamic>;
        return data['id'] as String?;
      }
    } catch (_) {}
    return null;
  }

  Future<Map<String, dynamic>> _paymentRequest(String path, {bool post = false}) async {
    if (_token == null || _token!.isEmpty) {
      throw StateError('Login terlebih dahulu untuk melakukan pembayaran.');
    }
    try {
      final uri = Uri.parse('$_baseUrl/api/checkout/$path');
      final response = await (post ? http.post(uri, headers: _headers) : http.get(uri, headers: _headers))
          .timeout(const Duration(seconds: 25));
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      if (response.statusCode != 200) throw StateError(data['error'] as String? ?? 'Pembayaran belum dapat diproses.');
      return data;
    } on StateError { rethrow; }
    catch (_) { throw StateError('Server pembayaran belum dapat dihubungi. Coba lagi.'); }
  }

  Future<Map<String, dynamic>> getCheckout(String activityId) => _paymentRequest(Uri.encodeComponent(activityId));
  Future<Map<String, dynamic>> confirmCheckout(String reference) => _paymentRequest('${Uri.encodeComponent(reference)}/confirm', post: true);
  Future<Map<String, dynamic>> checkPaymentStatus(String reference) => _paymentRequest('${Uri.encodeComponent(reference)}/status');

  /// Send a friend request to another player.
  Future<void> sendFriendRequest(String targetPlayerId) async {
    final response = await http.post(
      Uri.parse('$_baseUrl/api/friends/request'),
      headers: _headers,
      body: jsonEncode({'targetPlayerId': targetPlayerId}),
    );
    if (response.statusCode != 200) {
      try {
        final data = jsonDecode(response.body) as Map<String, dynamic>;
        throw StateError(data['error'] as String? ?? 'Gagal mengirim permintaan.');
      } catch (e) {
        if (e is StateError) rethrow;
        throw StateError('Gagal mengirim permintaan pertemanan.');
      }
    }
  }

  /// Cancel a pending friend request sent by current user.
  Future<void> cancelFriendRequest(String targetPlayerId) async {
    final response = await http.post(
      Uri.parse('$_baseUrl/api/friends/cancel'),
      headers: _headers,
      body: jsonEncode({'targetPlayerId': targetPlayerId}),
    );
    if (response.statusCode != 200) {
      try {
        final data = jsonDecode(response.body) as Map<String, dynamic>;
        throw StateError(data['error'] as String? ?? 'Gagal membatalkan permintaan.');
      } catch (e) {
        if (e is StateError) rethrow;
        throw StateError('Gagal membatalkan permintaan.');
      }
    }
  }

  /// Accept an incoming friend request from another player.
  Future<void> acceptFriendRequest(String requesterPlayerId) async {
    final response = await http.post(
      Uri.parse('$_baseUrl/api/friends/accept'),
      headers: _headers,
      body: jsonEncode({'requesterPlayerId': requesterPlayerId}),
    );
    if (response.statusCode != 200) {
      try {
        final data = jsonDecode(response.body) as Map<String, dynamic>;
        throw StateError(data['error'] as String? ?? 'Gagal menerima permintaan.');
      } catch (e) {
        if (e is StateError) rethrow;
        throw StateError('Gagal menerima permintaan pertemanan.');
      }
    }
  }

  /// Reject an incoming friend request from another player.
  Future<void> rejectFriendRequest(String requesterPlayerId) async {
    final response = await http.post(
      Uri.parse('$_baseUrl/api/friends/reject'),
      headers: _headers,
      body: jsonEncode({'requesterPlayerId': requesterPlayerId}),
    );
    if (response.statusCode != 200) {
      try {
        final data = jsonDecode(response.body) as Map<String, dynamic>;
        throw StateError(data['error'] as String? ?? 'Gagal menolak permintaan.');
      } catch (e) {
        if (e is StateError) rethrow;
        throw StateError('Gagal menolak permintaan pertemanan.');
      }
    }
  }

  /// Remove an existing friend.
  Future<void> removeFriend(String friendPlayerId) async {
    final response = await http.post(
      Uri.parse('$_baseUrl/api/friends/remove'),
      headers: _headers,
      body: jsonEncode({'friendPlayerId': friendPlayerId}),
    );
    if (response.statusCode != 200) {
      try {
        final data = jsonDecode(response.body) as Map<String, dynamic>;
        throw StateError(data['error'] as String? ?? 'Gagal menghapus pertemanan.');
      } catch (e) {
        if (e is StateError) rethrow;
        throw StateError('Gagal menghapus pertemanan.');
      }
    }
  }

  /// Fetch notifications.
  Future<List<Map<String, dynamic>>> getNotifications() async {
    try {
      final response = await http.get(
        Uri.parse('$_baseUrl/api/notifications'),
        headers: _headers,
      );
      if (response.statusCode == 200) {
        final list = jsonDecode(response.body) as List;
        return list.map((e) => Map<String, dynamic>.from(e as Map)).toList();
      }
    } catch (_) {}
    return [];
  }

  /// Mark notification as read.
  Future<void> markNotificationRead(int id) async {
    try {
      await http.post(
        Uri.parse('$_baseUrl/api/notifications/$id/read'),
        headers: _headers,
      );
    } catch (_) {}
  }

  /// Join a sports community.
  Future<void> joinCommunity(String sport) async {
    final response = await http.post(
      Uri.parse('$_baseUrl/api/communities/join'),
      headers: _headers,
      body: jsonEncode({'sport': sport}),
    );
    if (response.statusCode != 200) {
      try {
        final data = jsonDecode(response.body) as Map<String, dynamic>;
        throw StateError(data['error'] as String? ?? 'Gagal bergabung ke komunitas.');
      } catch (e) {
        if (e is StateError) rethrow;
        throw StateError('Gagal bergabung ke komunitas.');
      }
    }
  }

  /// Leave a sports community.
  Future<void> leaveCommunity(String sport) async {
    final response = await http.post(
      Uri.parse('$_baseUrl/api/communities/leave'),
      headers: _headers,
      body: jsonEncode({'sport': sport}),
    );
    if (response.statusCode != 200) {
      try {
        final data = jsonDecode(response.body) as Map<String, dynamic>;
        throw StateError(data['error'] as String? ?? 'Gagal keluar dari komunitas.');
      } catch (e) {
        if (e is StateError) rethrow;
        throw StateError('Gagal keluar dari komunitas.');
      }
    }
  }

  /// Get direct chat messages with a friend.
  Future<List<Map<String, dynamic>>> getDirectMessages(
    String targetPlayerId,
  ) async {
    final response = await http.get(
      Uri.parse('$_baseUrl/api/messages/${Uri.encodeComponent(targetPlayerId)}'),
      headers: _headers,
    ).timeout(const Duration(seconds: 10));
    if (response.statusCode != 200) {
      throw Exception('Riwayat chat gagal dimuat.');
    }
    final list = jsonDecode(utf8.decode(response.bodyBytes)) as List;
    return list.map((e) => Map<String, dynamic>.from(e as Map)).toList();
  }

  /// Send direct chat message to a friend.
  Future<Map<String, dynamic>?> sendDirectMessage(
    String targetPlayerId,
    String message,
  ) async {
    final response = await http.post(
      Uri.parse('$_baseUrl/api/messages/${Uri.encodeComponent(targetPlayerId)}'),
      headers: _headers,
      body: jsonEncode({'message': message}),
    ).timeout(const Duration(seconds: 10));
    if (response.statusCode == 200) {
      return jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
    }
    return null;
  }

  /// Get conversation metadata (unread counts, lastMessageAt)
  Future<List<Map<String, dynamic>>> getConversations() async {
    try {
      final response = await http.get(
        Uri.parse('$_baseUrl/api/messages/conversations'),
        headers: _headers,
      );
      if (response.statusCode == 200) {
        final list = jsonDecode(response.body) as List;
        return list.map((e) => Map<String, dynamic>.from(e as Map)).toList();
      }
    } catch (_) {}
    return [];
  }

  /// Switch current user's role (pemain, pemilik)
  Future<void> switchRole(String role) async {
    final response = await http.post(
      Uri.parse('$_baseUrl/api/user/role'),
      headers: _headers,
      body: jsonEncode({'role': role}),
    );
    if (response.statusCode != 200) {
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      throw StateError(data['error'] as String? ?? 'Gagal mengubah peran.');
    }
  }

  /// Admin: Get platform statistics (UC-15)
  Future<Map<String, dynamic>?> getAdminStats() async {
    try {
      final response = await http.get(
        Uri.parse('$_baseUrl/api/admin/stats'),
        headers: _headers,
      );
      if (response.statusCode == 200) {
        final data = jsonDecode(response.body) as Map<String, dynamic>;
        return data['stats'] as Map<String, dynamic>?;
      }
    } catch (_) {}
    throw StateError('Statistik gagal dimuat. Periksa sesi admin dan koneksi.');
  }

  /// Admin: Get list of all users (UC-12)
  Future<List<Map<String, dynamic>>> getAdminUsers() async {
    try {
      final response = await http.get(
        Uri.parse('$_baseUrl/api/admin/users'),
        headers: _headers,
      );
      if (response.statusCode == 200) {
        final data = jsonDecode(response.body) as Map<String, dynamic>;
        final list = data['users'] as List;
        return list.map((e) => Map<String, dynamic>.from(e as Map)).toList();
      }
    } catch (_) {}
    throw StateError('Daftar pengguna gagal dimuat. Periksa sesi admin dan koneksi.');
  }

  /// Admin: Update a user's role (UC-12)
  Future<String> updateAdminUserRole(int userId, String role) async {
    if (_token == null || _token!.isEmpty) {
      throw StateError('Sesi admin tidak ditemukan. Silakan login ulang sebagai admin.');
    }
    final response = await http.patch(
      Uri.parse('$_baseUrl/api/admin/users/$userId/role'),
      headers: _headers,
      body: jsonEncode({'role': role}),
    );
    Map<String, dynamic> data = {};
    try {
      final decoded = jsonDecode(response.body);
      if (decoded is Map) data = Map<String, dynamic>.from(decoded);
    } catch (_) {}
    if (response.statusCode != 200 || data['success'] != true) {
      throw StateError(
        data['error'] as String? ??
            'Gagal memperbarui peran (HTTP ${response.statusCode}).',
      );
    }
    return data['role'] as String? ?? role;
  }

  /// Admin: Delete a user (UC-12)
  Future<void> deleteAdminUser(int userId) async {
    final response = await http.delete(
      Uri.parse('$_baseUrl/api/admin/users/$userId'),
      headers: _headers,
    );
    if (response.statusCode != 200) {
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      throw StateError(data['error'] as String? ?? 'Gagal menghapus pengguna.');
    }
  }

  /// Admin: Delete an activity / agenda (UC-14)
  Future<void> deleteAdminActivity(String activityId) async {
    final response = await http.delete(
      Uri.parse('$_baseUrl/api/admin/activities/$activityId'),
      headers: _headers,
    );
    if (response.statusCode != 200) {
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      throw StateError(data['error'] as String? ?? 'Gagal menghapus kegiatan.');
    }
  }

  /// Owner: Get owned venues
  Future<List<Map<String, dynamic>>> getOwnerVenues() async {
    final data = await _ownerRequest('venues');
    return (data['venues'] as List)
        .map((e) => Map<String, dynamic>.from(e as Map)).toList();
  }

  Future<Map<String, dynamic>> createOwnerVenue({
    required String name,
    required String sport,
    required String address,
    String description = '',
  }) => _ownerRequest('venues', body: {
    'name': name, 'sport': sport, 'address': address, 'description': description,
  });

  Future<Map<String, dynamic>> _ownerRequest(String path, {Map<String, dynamic>? body}) async {
    if (_token == null || _token!.isEmpty) {
      throw StateError('Silakan login sebagai pemilik lapangan terlebih dahulu.');
    }
    try {
      final uri = Uri.parse('$_baseUrl/api/owner/$path');
      final response = await (body == null
          ? http.get(uri, headers: _headers)
          : http.post(uri, headers: _headers, body: jsonEncode(body)))
          .timeout(const Duration(seconds: 20));
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      if (response.statusCode != 200 && response.statusCode != 201) {
        throw StateError(data['error'] as String? ?? 'Gagal memproses data lapangan.');
      }
      return data;
    } on StateError {
      rethrow;
    } catch (_) {
      throw StateError('Server lapangan belum dapat dihubungi. Coba lagi.');
    }
  }

  /// Owner: Get bookings for owned venues
  Future<List<Map<String, dynamic>>> getOwnerBookings() async {
    final data = await _ownerRequest('bookings');
    return (data['bookings'] as List)
        .map((e) => Map<String, dynamic>.from(e as Map)).toList();
  }

  /// Owner: Update booking status (confirm, reject)
  Future<void> updateOwnerBookingStatus(int bookingId, String status) async {
    final response = await http.post(
      Uri.parse('$_baseUrl/api/owner/bookings/$bookingId/status'),
      headers: _headers,
      body: jsonEncode({'status': status}),
    );
    if (response.statusCode != 200) {
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      throw StateError(data['error'] as String? ?? 'Gagal mengubah status booking.');
    }
  }

  /// Clear local token (logout).
  void logout() {
    _token = null;
  }
}
