# Pengujian QRIS Midtrans Sandbox

1. Isi `MIDTRANS_SERVER_KEY` pada `server/config.local.json` dengan Server Key **Sandbox**. Tetapkan `MIDTRANS_IS_PRODUCTION` ke `false`. Key hanya disimpan di backend. Akun perlu izin Core API untuk charge dan status.
2. Dari folder `server`, jalankan `dart run bin/server.dart`. Server menambahkan kolom dan status pembayaran yang diperlukan pada database saat mulai.
3. Login di aplikasi, pilih aktivitas berbayar yang belum dimulai dan masih memiliki slot, lalu buka pembayaran. Pastikan terdapat label **MIDTRANS QRIS SANDBOX**.
4. Tekan **Salin Kode QRIS**, buka [QRIS Simulator](https://simulator.sandbox.midtrans.com/qris/index), tempel QR string, dan simulasikan pembayaran berhasil. Jika respons gateway hanya menyediakan gambar QR, gunakan QR tersebut di simulator.
5. Aplikasi memeriksa status setiap 5 detik selama pembayaran pending. Tombol **Periksa pembayaran** juga dapat digunakan. Sebelum simulator menyelesaikan pembayaran, tombol ini harus tetap menampilkan pending dan tidak boleh mendaftarkan peserta.
6. Setelah status Midtrans `settlement`, aplikasi menampilkan sukses. Periksa bahwa peserta, jumlah slot terisi, dan notifikasi hanya bertambah sekali, termasuk saat tombol ditekan lagi atau webhook dikirim ulang.
7. Untuk menguji webhook, atur Payment Notification URL di dashboard Sandbox menjadi `https://<alamat-backend-publik>/api/midtrans/webhook`. Midtrans tidak dapat menghubungi localhost; gunakan endpoint HTTPS pengembangan yang bisa diakses publik. Tanpa webhook publik, pemeriksaan status dari halaman pembayaran tetap bekerja. Handler selalu mengambil status asli melalui API Midtrans dan tidak mempercayai isi status yang dikirim pemanggil.
8. Uji pembayaran expired/deny/cancel di simulator. Status tersebut tidak boleh mendaftarkan peserta. Buka pembayaran kembali untuk membuat transaksi baru setelah gateway menutup transaksi lama. Tombol kembali hanya meninggalkan halaman; transaksi pending tetap bisa dibuka lagi.

Transaksi lama tanpa penanda lingkungan tidak dipakai lagi sebagai QR Midtrans. QR cadangan buatan lokal dan endpoint konfirmasi simulasi tanpa verifikasi telah dihapus dari alur online. Referensi disimpan sebelum charge sehingga kegagalan koneksi dapat dipulihkan melalui GET Status tanpa langsung membuat order baru. Jangan mengubah harga aktivitas ketika masih ada transaksi pending.

Pemeriksaan otomatis dari folder `server`: `dart --suppress-analytics run tool/check_midtrans.dart`. Tambahkan `--sandbox` untuk mengecek koneksi dan kredensial Sandbox tanpa membuat tagihan. Tes aplikasi: `flutter test test/checkout_test.dart`.

Uji integrasi dengan backend yang sudah berjalan: `dart --suppress-analytics run tool/check_checkout_api.dart`. Skrip ini membuat dua transaksi Sandbox Rp17.000 dan Rp42.000, memeriksa QR dan nominal di Midtrans, menguji konfirmasi pending serta kepemilikan transaksi, lalu membatalkan transaksi Sandbox dan menghapus data uji sementara. Skrip menolak konfigurasi produksi.

Referensi: [QRIS Core API](https://docs.midtrans.com/reference/qris), [notifikasi dan verifikasi](https://docs.midtrans.com/docs/https-notification-webhooks), [access keys](https://docs.midtrans.com/docs/access-keys).
