import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../shared/widgets/klik_ui.dart';
import '../../auth/logic/session_provider.dart';

class OwnerVenueFormScreen extends ConsumerStatefulWidget {
  const OwnerVenueFormScreen({super.key});

  @override
  ConsumerState<OwnerVenueFormScreen> createState() =>
      _OwnerVenueFormScreenState();
}

class _OwnerVenueFormScreenState extends ConsumerState<OwnerVenueFormScreen> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _address = TextEditingController();
  final _description = TextEditingController();
  String _sport = sports.first;
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _address.dispose();
    _description.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving || !_form.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final venue = await ref
          .read(authApiClientProvider)
          .createOwnerVenue(
            name: _name.text.trim(),
            sport: _sport,
            address: _address.text.trim(),
            description: _description.text.trim(),
          );
      if (mounted) Navigator.of(context).pop(venue);
    } catch (error) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = error is StateError
              ? error.message.toString()
              : 'Gagal menambahkan lapangan. Coba lagi.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Tambah Lapangan')),
    body: SafeArea(
      child: Form(
        key: _form,
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            const Text(
              'Tambahkan setiap lapangan secara terpisah agar masing-masing dapat dipesan. Gunakan nama berbeda, misalnya Lapangan Futsal A dan Lapangan Futsal B.',
            ),
            const SizedBox(height: 20),
            TextFormField(
              controller: _name,
              enabled: !_saving,
              maxLength: 200,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(labelText: 'Nama lapangan'),
              validator: (value) => value == null || value.trim().isEmpty
                  ? 'Nama lapangan wajib diisi.'
                  : null,
            ),
            const SizedBox(height: 16),
            DropdownButtonFormField<String>(
              initialValue: _sport,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Olahraga'),
              items: sports
                  .map(
                    (sport) =>
                        DropdownMenuItem(value: sport, child: Text(sport)),
                  )
                  .toList(),
              onChanged: _saving
                  ? null
                  : (value) => setState(() => _sport = value!),
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _address,
              enabled: !_saving,
              maxLength: 300,
              minLines: 2,
              maxLines: 4,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(labelText: 'Alamat lengkap'),
              validator: (value) => value == null || value.trim().isEmpty
                  ? 'Alamat lapangan wajib diisi.'
                  : null,
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _description,
              enabled: !_saving,
              maxLength: 2000,
              minLines: 3,
              maxLines: 6,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                labelText: 'Deskripsi dan fasilitas (opsional)',
              ),
            ),
            if (_error != null) ...[
              const SizedBox(height: 16),
              Text(
                _error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ],
            const SizedBox(height: 20),
            KButton('Simpan Lapangan', busy: _saving, onPressed: _save),
          ],
        ),
      ),
    ),
  );
}
