import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../core/network/api_client.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/session/auth_state.dart';
import '../../../core/session/company_context.dart';
import '../../analysis/models/evaluation_result.dart';
import '../../company/data/company_repository.dart';
import '../../company/models/company_models.dart';

class DashboardData {
  const DashboardData({
    required this.companyId,
    required this.companyName,
    required this.role,
    required this.companyDetail,
    required this.latestResult,
    required this.availability,
  });

  final int companyId;
  final String companyName;
  final CompanyRole role;
  final CompanyDetail? companyDetail;
  final EvaluationResult? latestResult;
  final EvaluationAvailability availability;
}

final dashboardRepositoryProvider = Provider<DashboardRepository>((ref) {
  return DashboardRepository(
    ref.watch(apiClientProvider),
    ref.watch(companyRepositoryProvider),
  );
});

final dashboardProvider = FutureProvider.autoDispose<DashboardData?>((
  ref,
) async {
  final companyState = ref.watch(companyContextProvider);
  final membership = companyState.selectedMembership;
  final revision = companyState.contextRevision;

  if (membership == null) {
    return null;
  }

  final apiClient = ref.watch(apiClientProvider);
  final cancelToken = apiClient.createCancelToken();
  ref.onDispose(() {
    cancelToken.cancel('Dashboard disposed');
    apiClient.releaseCancelToken(cancelToken);
  });

  final data = await ref
      .read(dashboardRepositoryProvider)
      .loadDashboard(
        companyId: membership.companyId,
        companyName: membership.companyName,
        role: membership.role,
        cancelToken: cancelToken,
      );

  if (ref.read(companyContextProvider).contextRevision != revision) {
    return null;
  }

  return data;
});

class DashboardRepository {
  DashboardRepository(this._client, this._companyRepo);

  final ApiClient _client;
  final CompanyRepository _companyRepo;

  Future<EvaluationResult?> getLatestResults(
    int companyId, {
    CancelToken? cancelToken,
  }) async {
    try {
      final response = await _client.get<Map<String, dynamic>>(
        '/api/evaluations/results/me',
        queryParameters: {'company_id': companyId},
        cancelToken: cancelToken,
      );
      final data = response.data;
      if (data == null) return null;
      return EvaluationResult.fromJson(data);
    } on ApiException catch (e) {
      if (e.isNotFound && e.detailCode == 'No evaluations found') {
        return null;
      }
      rethrow;
    }
  }

  Future<DashboardData> loadDashboard({
    required int companyId,
    required String companyName,
    required CompanyRole role,
    CancelToken? cancelToken,
  }) async {
    final resultsFuture = getLatestResults(companyId, cancelToken: cancelToken);
    final companyFuture = _companyRepo.getCompany(
      companyId,
      cancelToken: cancelToken,
    );

    final latestResult = await resultsFuture;
    final companyDetail = await companyFuture;

    final availability = EvaluationAvailability.evaluate(
      company: companyDetail,
      role: role,
      now: DateTime.now(),
    );

    return DashboardData(
      companyId: companyId,
      companyName: companyName,
      role: role,
      companyDetail: companyDetail,
      latestResult: latestResult,
      availability: availability,
    );
  }
}

/// Formatea el periodo de 6 meses coherente con `UserHomeComponent.getPeriodo`.
String formatEvaluationPeriod(DateTime endDate) {
  final startDate = DateTime(endDate.year, endDate.month - 5, 1);
  final monthFmt = DateFormat('MMMM', 'es');
  String cap(String s) => s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);

  final startMonth = cap(monthFmt.format(startDate));
  final endMonth = cap(monthFmt.format(endDate));
  if (startDate.year != endDate.year) {
    return '$startMonth ${startDate.year} – $endMonth ${endDate.year}';
  }
  return '$startMonth – $endMonth ${endDate.year}';
}
