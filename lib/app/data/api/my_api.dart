import '../../utils/constants.dart';
import '../../utils/string_utils.dart';

abstract class Api {
  // static const baseUrl = 'http://192.168.18.15:8000/api';
  static const String defaultBaseUrl = 'https://attamana.freightapp.in:444/api';
  // static const defaultBaseUrl = 'https://demoerp.freightapp.in:444/api';

  /// Membaca baseUrl dinamis dari GetStorage.
  /// Jika belum ada, gunakan defaultBaseUrl.
  static String get baseUrl {
    final storedUrl = storage.read(kBaseUrl);
    if (storedUrl != null && storedUrl.toString().trim().isNotEmpty) {
      return storedUrl.toString().trim();
    }
    return defaultBaseUrl;
  }

  static String get token => '$baseUrl/login';
  static String get login => '$baseUrl/uslogin';

  //api delivery orders
  static String get deliveryOrder => '$baseUrl/list_do';
  static String get detaiDeliveryOrder => '$baseUrl/detail_do';
  static String get onGoingDeliveryOrder => '$baseUrl/list_ongoing_do';
  static String get selesaiLoadingDo => '$baseUrl/loading_do';
  static String get deliveredDo => '$baseUrl/delivered_do';
  static String get pickupDo => '$baseUrl/pickup_do';
  static String get historyDo => '$baseUrl/list_history_do';
  static String get historyDoDetail => '$baseUrl/detail_do';
  static String get sinkronisasiDoLokal => '$baseUrl/sinkronisasi_do_lokal';

  // VERSI 52: notifikasi job (Firebase) — endpoint sama dengan aplikasi sales
  static String get notifikasiPerangkat => '$baseUrl/notifikasi/perangkat';
  static String get notifikasiPerangkatHapus => '$baseUrl/notifikasi/perangkat/hapus';
  static String get notifikasiBaca => '$baseUrl/notifikasi/baca';
}
