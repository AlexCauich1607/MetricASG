import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_client.dart';
import '../../../core/session/auth_state.dart';
import '../../../core/session/company_context.dart';
import '../models/company_models.dart';

final companyRepositoryProvider = Provider<CompanyRepository>((ref) {
  return CompanyRepository(ref.watch(apiClientProvider));
});

final selectedCompanyDetailProvider =
    FutureProvider.autoDispose<CompanyDetail?>((ref) async {
      final companyState = ref.watch(companyContextProvider);
      final companyId = companyState.selectedCompanyId;
      final revision = companyState.contextRevision;

      if (companyId == null) {
        return null;
      }

      final apiClient = ref.watch(apiClientProvider);
      final cancelToken = apiClient.createCancelToken();
      ref.onDispose(() {
        cancelToken.cancel('Provider disposed');
        apiClient.releaseCancelToken(cancelToken);
      });

      final detail = await ref
          .read(companyRepositoryProvider)
          .getCompany(companyId, cancelToken: cancelToken);

      // Evita devolver datos de otra empresa si el contexto cambió en vuelo.
      if (ref.read(companyContextProvider).contextRevision != revision) {
        return null;
      }
      return detail;
    });

final companyMembersProvider = FutureProvider.autoDispose<List<CompanyMember>>((
  ref,
) async {
  final companyId = ref.watch(companyContextProvider).selectedCompanyId;
  if (companyId == null) {
    return const [];
  }

  final apiClient = ref.watch(apiClientProvider);
  final cancelToken = apiClient.createCancelToken();
  ref.onDispose(() {
    cancelToken.cancel('Provider disposed');
    apiClient.releaseCancelToken(cancelToken);
  });

  return ref
      .read(companyRepositoryProvider)
      .listMembers(companyId, cancelToken: cancelToken);
});

final companySectorsProvider =
    FutureProvider.autoDispose<List<CompanyCatalogOption>>((ref) async {
      return ref.read(companyRepositoryProvider).listSectors();
    });

final companySizesProvider =
    FutureProvider.autoDispose<List<CompanyCatalogOption>>((ref) async {
      return ref.read(companyRepositoryProvider).listSizes();
    });

class CompanyRepository {
  CompanyRepository(this._client);

  final ApiClient _client;

  Future<CompanyDetail> getCompany(
    int companyId, {
    CancelToken? cancelToken,
  }) async {
    final response = await _client.get<Map<String, dynamic>>(
      '/api/companies/$companyId',
      cancelToken: cancelToken,
    );
    return CompanyDetail.fromJson(response.data ?? const <String, dynamic>{});
  }

  Future<List<CompanyMember>> listMembers(
    int companyId, {
    CancelToken? cancelToken,
  }) async {
    final response = await _client.get<List<dynamic>>(
      '/api/companies/$companyId/members',
      cancelToken: cancelToken,
    );
    return (response.data ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(CompanyMember.fromJson)
        .toList();
  }

  Future<List<CompanyCatalogOption>> listSectors() =>
      _listCatalog('/api/company-sectors/');

  Future<List<CompanyCatalogOption>> listSizes() =>
      _listCatalog('/api/company-sizes/');

  Future<List<CompanyCatalogOption>> _listCatalog(String path) async {
    const limit = 100;
    final items = <CompanyCatalogOption>[];
    final cancelToken = _client.createCancelToken();
    try {
      var offset = 0;
      while (true) {
        final response = await _client.get<List<dynamic>>(
          path,
          queryParameters: {'limit': limit, 'offset': offset},
          cancelToken: cancelToken,
        );
        final page = response.data ?? const [];
        items.addAll(page
            .whereType<Map<String, dynamic>>()
            .map(CompanyCatalogOption.fromJson));
        if (page.length < limit) {
          return items;
        }
        offset += page.length;
      }
    } finally {
      _client.releaseCancelToken(cancelToken);
    }
  }

  Future<int> createCompany({
    required String name,
    int? sectorId,
    int? sizeId,
  }) async {
    final response = await _client.post<Map<String, dynamic>>(
      '/api/companies',
      data: {
        'name': name.trim(),
        if (sectorId != null) 'sector_id': sectorId,
        if (sizeId != null) 'size_id': sizeId,
      },
    );
    return (response.data?['id'] as num).toInt();
  }

  Future<int> acceptInvitation(String token) async {
    final response = await _client.post<Map<String, dynamic>>(
      '/api/company-invitations/accept',
      data: {'token': token.trim()},
    );
    return (response.data?['company_id'] as num).toInt();
  }
}
