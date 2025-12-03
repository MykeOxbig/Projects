// lib/services/vending_service.dart
import 'dart:async';
import 'dart:convert';
import 'package:supabase_flutter/supabase_flutter.dart';

class VendingService {
  VendingService({this.machineId = 'VM-001'});
  final String machineId;

  /// Create a vend job (handles stock RPC + row/col lookup on server)
  Future<String> createJob({required int productId, int qty = 1}) async {
    final supa = Supabase.instance.client;
    final resp = await supa.functions.invoke(
      'create_dispense_job',
      body: {'machine_id': machineId, 'product_id': productId, 'qty': qty},
    );
    final data = (resp.data is String) ? jsonDecode(resp.data) : resp.data;
    if (data == null || data['id'] == null) {
      throw Exception('Failed to create job: $data');
    }
    return data['id'] as String;
  }

  /// Listen for a single job’s status until terminal state
  Stream<String> watchJobStatus(String jobId) {
    final supa = Supabase.instance.client;
    // realtime on one row
    return supa
        .from('dispense_jobs:id=eq.$jobId')
        .stream(primaryKey: ['id'])
        .map(
          (rows) => rows.isEmpty ? 'unknown' : (rows.last['status'] as String),
        );
  }

  /// Convenience: create and wait for completion
  Future<String> vendAndWait({required int productId}) async {
    final jobId = await createJob(productId: productId, qty: 1);
    final c = Completer<String>();
    final sub = watchJobStatus(jobId).listen((s) {
      if (s == 'success' || s == 'failed') {
        c.complete(s);
      }
    });
    try {
      final r = await c.future.timeout(const Duration(seconds: 25));
      return r;
    } finally {
      await sub.cancel();
    }
  }
}
