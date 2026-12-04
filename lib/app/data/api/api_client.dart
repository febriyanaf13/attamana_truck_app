import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:get/get.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path/path.dart' as p;

import '../../components/dialog/custom_dialog.dart';
import '../../modules/auth/providers/auth_provider.dart';
import '../../routes/app_pages.dart';
import '../../utils/constants.dart';
import '../../utils/string_utils.dart';

/// VERSI 50: dasar semua provider API.
/// - token dibaca dari storage SETIAP request (dulu dibaca sekali saat provider dibuat,
///   sehingga token baru setelah splash / login tidak terpakai)
/// - VERSI 69: bila server menjawab token kedaluwarsa / tidak valid -> logout otomatis ke halaman login
///   (dulu token diminta ulang diam-diam lalu request diulang, sehingga driver tidak pernah logout)
/// - timeout 60 detik (default GetConnect 5 detik terlalu pendek untuk upload foto)
class ApiClient extends GetConnect {
  ApiClient() : super(timeout: const Duration(seconds: 60));

  /// akun API aplikasi (sama dengan yang dipakai di halaman splash sebelumnya)
  static const String apiUsername = 'attamanadriver';
  static const String apiPassword = 'febrimobile150708';

  Map<String, String> get authHeaders => {
        "Authorization": "Bearer ${storage.read(kToken) ?? ''}",
        "Accept": "application/json",
      };

  /// minta token baru. Server mewajibkan parameter version = versi aplikasi
  /// (dibandingkan dengan tabel tokens). Mengembalikan pesan error, atau null bila berhasil.
  static Future<String?> mintaToken() async {
    try {
      final info = await PackageInfo.fromPlatform();
      final r = await AuthProvider()
          .reqToken(apiUsername, apiPassword, version: info.version);
      if (r.status.isOk && r.body is Map && r.body['success'] == true) {
        storage.write(kToken, r.body['token']);

        // Simpan Base URL dinamis dari response jika ada
        final dynamicUrl =
            r.body['base_url'] ?? r.body['url'] ?? r.body['baseUrl'];
        if (dynamicUrl != null && dynamicUrl.toString().trim().isNotEmpty) {
          String newUrl = dynamicUrl.toString().trim();
          if (newUrl.endsWith('/')) {
            newUrl = newUrl.substring(0, newUrl.length - 1);
          }
          storage.write(kBaseUrl, newUrl);
        }

        return null;
      }
      if (r.body is Map && r.body['message'] != null) {
        return r.body['message'].toString();
      }
      return 'Token API tidak bisa diambil (${r.statusCode ?? 'tidak ada koneksi'})';
    } catch (e) {
      return 'Token API tidak bisa diambil: $e';
    }
  }

  /// VERSI 69: status penolakan middleware JWT di server (App\Http\Middleware\JwtMiddleware),
  /// dijawab HTTP 200 tanpa "success"
  static const Set<String> _statusToken = {
    'token is expired',
    'token is invalid',
    'authorization token not found',
  };

  /// true bila jawaban server adalah penolakan middleware JWT (atau HTTP 401)
  static bool tokenBermasalah(Response r) {
    if (r.statusCode == 401) return true;
    final b = r.body;
    if (b is Map && b['success'] == null && b['status'] is String) {
      return _statusToken
          .contains(b['status'].toString().trim().toLowerCase());
    }
    return false;
  }

  /// jalankan request; VERSI 69: bila token bermasalah -> logout otomatis (sekali, lihat [SesiBerakhir]).
  /// Jawaban tetap dikembalikan ke pemanggil; data offline (antrean DO) tidak dihapus.
  Future<Response> jalankan(Future<Response> Function() buat) async {
    final r = await buat();
    if (tokenBermasalah(r)) {
      if (kDebugMode) print('token bermasalah (${r.body}), logout otomatis');
      SesiBerakhir.logoutOtomatis();
    }
    return r;
  }

  Future<Response> postApi(String url, dynamic Function() body) =>
      jalankan(() => post(url, body(), headers: authHeaders));

  Future<Response> getApi(String url) =>
      jalankan(() => get(url, headers: authHeaders));

  /// multipart: field biasa + file per kunci (mis. 'file_foto[]').
  /// File yang sudah tidak ada di HP dilewati.
  static FormData formMultipart(
      Map<String, dynamic> fields, Map<String, List<String>> files) {
    final form = FormData({});
    fields.forEach((k, v) {
      if (v != null) form.fields.add(MapEntry(k, v.toString()));
    });
    files.forEach((kunci, daftar) {
      for (final path in daftar) {
        final f = File(path);
        if (path.isEmpty || !f.existsSync()) continue;
        form.files.add(MapEntry(
          kunci,
          MultipartFile(f.readAsBytesSync(), filename: p.basename(path)),
        ));
      }
    });
    return form;
  }

  // ---------- pembacaan jawaban ----------

  /// true bila tidak ada koneksi / timeout (request tidak sampai / jawabannya tidak diterima)
  static bool gagalKoneksi(Response r) => r.statusCode == null;

  static bool sukses(Response r) =>
      r.status.isOk && r.body is Map && r.body['success'] == true;

  static String pesan(Response r, [String bawaan = 'Terjadi kesalahan']) {
    if (gagalKoneksi(r)) {
      return 'Tidak ada koneksi ke server';
    }
    if (r.statusCode == 413) {
      return 'Ukuran foto terlalu besar untuk diterima server (413). Hubungi admin untuk menaikkan batas upload.';
    }
    if (r.body is Map) {
      final b = r.body as Map;
      if (b['message'] != null && b['message'].toString().isNotEmpty) {
        return b['message'].toString();
      }
      if (b['status'] != null) {
        return 'Sesi API ditolak server: ${b['status']}';
      }
    }
    if ((r.statusCode ?? 0) >= 500) {
      return 'Terjadi masalah pada server (${r.statusCode})';
    }
    return bawaan;
  }

  /// VERSI 50.1: gangguan sementara di server -> simpan di antrean & kirim ulang nanti
  /// (bukan penolakan aturan seperti stok kurang / tutup buku)
  static bool cobaLagi(Response r) {
    if ((r.statusCode ?? 0) >= 500) return true;
    final b = r.body;
    return b is Map && b['coba_lagi'] == true;
  }
}

/// VERSI 69: logout otomatis saat token API ditolak server (kedaluwarsa / tidak valid).
/// Sama dengan tombol Sign Out di halaman Akun, tanpa konfirmasi. Antrean DO offline & data DO di HP
/// TIDAK dihapus: dikirim otomatis setelah driver login lagi. Token notifikasi (FCM) dibiarkan terdaftar.
class SesiBerakhir {
  SesiBerakhir._();

  /// cegah logout / pesan ganda saat beberapa request ditolak bersamaan (mis. muat daftar DO + sinkron)
  static bool _sedangLogout = false;

  static bool get _masihLogin => storage.read(kSesionAuth) == true;

  static void logoutOtomatis() {
    if (_sedangLogout || !_masihLogin) return;
    _sedangLogout = true;

    storage.remove(kLogin);
    storage.write(kSesionAuth, false);
    storage.remove(kToken);

    // beri jeda sebentar supaya halaman yang sedang menerima jawaban selesai memproses,
    // lalu semua halaman/dialog ditutup dan diarahkan ke login (sekali saja)
    Future.delayed(const Duration(milliseconds: 400), () {
      try {
        Get.closeAllSnackbars();
      } catch (_) {}
      Get.offAllNamed(Routes.LOGIN);
      Future.delayed(const Duration(milliseconds: 500), () {
        _sedangLogout = false;
        dialogWarning('Sesi Berakhir',
            'Sesi login Anda sudah habis. Silakan login kembali.');
      });
    });
  }
}
