import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../network/api_exception.dart';
import 'auth_state.dart';

enum CompanyRole {
  companyAdmin('COMPANY_ADMIN', 'Administrador empresarial'),
  asgManager('ASG_MANAGER', 'Responsable ASG'),
  collaborator('COLLABORATOR', 'Colaborador'),
  auditor('AUDITOR', 'Auditor');

  const CompanyRole(this.apiValue, this.label);
  final String apiValue;
  final String label;

  bool get canEditDraft =>
      this == CompanyRole.companyAdmin ||
      this == CompanyRole.asgManager ||
      this == CompanyRole.collaborator;

  bool get canSubmitEvaluation =>
      this == CompanyRole.companyAdmin || this == CompanyRole.asgManager;

  bool get canManageImprovementActions =>
      this == CompanyRole.companyAdmin || this == CompanyRole.asgManager;

  bool get canDeleteImprovementAction => this == CompanyRole.companyAdmin;

  bool get canManageCompanyMembers => this == CompanyRole.companyAdmin;

  static CompanyRole fromApi(String raw) {
    return CompanyRole.values.firstWhere(
      (value) => value.apiValue == raw,
      orElse: () => CompanyRole.auditor,
    );
  }
}

class UserCompanyMembership {
  const UserCompanyMembership({
    required this.membershipId,
    required this.companyId,
    required this.companyName,
    required this.role,
    required this.joinedAt,
  });

  final int membershipId;
  final int companyId;
  final String companyName;
  final CompanyRole role;
  final DateTime joinedAt;

  factory UserCompanyMembership.fromJson(Map<String, dynamic> json) {
    return UserCompanyMembership(
      membershipId: (json['membership_id'] as num).toInt(),
      companyId: (json['company_id'] as num).toInt(),
      companyName: (json['company_name'] as String?) ?? '',
      role: CompanyRole.fromApi((json['role'] as String?) ?? ''),
      joinedAt: DateTime.parse(json['joined_at'] as String),
    );
  }
}

class CompanyContextState {
  const CompanyContextState({
    this.memberships = const [],
    this.selectedCompanyId,
    this.loading = false,
    this.errorMessage,
    this.contextRevision = 0,
    this.lockedByEvaluation = false,
  });

  final List<UserCompanyMembership> memberships;
  final int? selectedCompanyId;
  final bool loading;
  final String? errorMessage;
  final int contextRevision;
  final bool lockedByEvaluation;

  UserCompanyMembership? get selectedMembership {
    final id = selectedCompanyId;
    if (id == null) {
      return null;
    }
    for (final item in memberships) {
      if (item.companyId == id) {
        return item;
      }
    }
    return null;
  }

  CompanyRole? get selectedRole => selectedMembership?.role;

  CompanyContextState copyWith({
    List<UserCompanyMembership>? memberships,
    int? selectedCompanyId,
    bool clearSelectedCompanyId = false,
    bool? loading,
    String? errorMessage,
    bool clearErrorMessage = false,
    int? contextRevision,
    bool? lockedByEvaluation,
  }) {
    return CompanyContextState(
      memberships: memberships ?? this.memberships,
      selectedCompanyId:
          clearSelectedCompanyId
              ? null
              : (selectedCompanyId ?? this.selectedCompanyId),
      loading: loading ?? this.loading,
      errorMessage:
          clearErrorMessage ? null : (errorMessage ?? this.errorMessage),
      contextRevision: contextRevision ?? this.contextRevision,
      lockedByEvaluation: lockedByEvaluation ?? this.lockedByEvaluation,
    );
  }
}

final companyContextProvider =
    StateNotifierProvider<CompanyContextNotifier, CompanyContextState>((ref) {
      final initialAuth = ref.read(authStateProvider);
      final notifier = CompanyContextNotifier(
        ref,
        initialState: CompanyContextState(loading: initialAuth.isAuthenticated),
      );

      ref.listen<AuthState>(authStateProvider, (previous, next) {
        if (!next.isAuthenticated) {
          notifier.clear();
        } else if (previous?.isAuthenticated != true ||
            (next.user?.id != null && previous?.user?.id != next.user?.id)) {
          notifier.loadMemberships();
        }
      });

      if (initialAuth.isAuthenticated) {
        Future.microtask(notifier.loadMemberships);
      }

      return notifier;
    });

class CompanyContextNotifier extends StateNotifier<CompanyContextState> {
  CompanyContextNotifier(
    this._ref, {
    CompanyContextState initialState = const CompanyContextState(),
  }) : super(initialState);

  static const _storageKey = 'metricasg_selected_company_id';

  final Ref _ref;
  CancelToken? _activeCancelToken;
  int _loadGeneration = 0;

  Future<void> loadMemberships({int? preferredCompanyId}) async {
    final auth = _ref.read(authStateProvider);
    if (!auth.isAuthenticated) {
      return;
    }

    final apiClient = _ref.read(apiClientProvider);
    _activeCancelToken?.cancel('Reloading memberships');
    final cancelToken = apiClient.createCancelToken();
    _activeCancelToken = cancelToken;

    final loadGen = ++_loadGeneration;
    final authGen = apiClient.authGeneration;
    final currentRevision = state.contextRevision;

    state = state.copyWith(loading: true, clearErrorMessage: true);

    try {
      final response = await apiClient.get<List<dynamic>>(
        '/api/companies/me/memberships',
        cancelToken: cancelToken,
      );

      if (!mounted ||
          loadGen != _loadGeneration ||
          apiClient.authGeneration != authGen ||
          state.contextRevision != currentRevision ||
          !_ref.read(authStateProvider).isAuthenticated) {
        return;
      }

      final rawList = response.data ?? const [];
      final memberships =
          rawList
              .whereType<Map<String, dynamic>>()
              .map(UserCompanyMembership.fromJson)
              .toList();

      final prefs = _ref.read(sharedPreferencesProvider);
      final storedId = prefs?.getInt(_storageKey);
      final candidateId =
          preferredCompanyId ?? state.selectedCompanyId ?? storedId;

      int? nextSelectedId;
      if (candidateId != null &&
          memberships.any((m) => m.companyId == candidateId)) {
        nextSelectedId = candidateId;
      } else if (memberships.isNotEmpty) {
        nextSelectedId = memberships.first.companyId;
      }

      await _persistSelectedCompanyId(nextSelectedId);
      if (!mounted ||
          loadGen != _loadGeneration ||
          apiClient.authGeneration != authGen ||
          !_ref.read(authStateProvider).isAuthenticated) {
        return;
      }

      state = state.copyWith(
        memberships: memberships,
        selectedCompanyId: nextSelectedId,
        clearSelectedCompanyId: nextSelectedId == null,
        loading: false,
        clearErrorMessage: true,
        contextRevision: state.contextRevision + 1,
      );
    } on ApiException catch (e) {
      if (e.isCancelled ||
          !mounted ||
          loadGen != _loadGeneration ||
          apiClient.authGeneration != authGen ||
          !_ref.read(authStateProvider).isAuthenticated) {
        return;
      }
      state = state.copyWith(loading: false, errorMessage: e.message);
    } catch (_) {
      if (!mounted ||
          loadGen != _loadGeneration ||
          apiClient.authGeneration != authGen ||
          !_ref.read(authStateProvider).isAuthenticated) {
        return;
      }
      state = state.copyWith(
        loading: false,
        errorMessage: 'No se pudieron cargar tus empresas.',
      );
    } finally {
      apiClient.releaseCancelToken(cancelToken);
      if (identical(_activeCancelToken, cancelToken)) {
        _activeCancelToken = null;
      }
    }
  }

  Future<bool> selectCompany(int companyId) async {
    if (state.lockedByEvaluation) {
      return false;
    }
    if (state.selectedCompanyId == companyId) {
      return true;
    }
    final exists = state.memberships.any((m) => m.companyId == companyId);
    if (!exists) {
      return false;
    }

    _ref.read(apiClientProvider).cancelAllPending('Company context switched');
    await _persistSelectedCompanyId(companyId);

    state = state.copyWith(
      selectedCompanyId: companyId,
      contextRevision: state.contextRevision + 1,
    );
    return true;
  }

  void setLockedByEvaluation(bool locked) {
    if (state.lockedByEvaluation != locked) {
      state = state.copyWith(lockedByEvaluation: locked);
    }
  }

  Future<void> clear() async {
    _activeCancelToken?.cancel('Session cleared');
    _activeCancelToken = null;
    await _persistSelectedCompanyId(null);
    state = CompanyContextState(contextRevision: state.contextRevision + 1);
  }

  Future<void> _persistSelectedCompanyId(int? companyId) async {
    final prefs = _ref.read(sharedPreferencesProvider);
    if (prefs == null) {
      return;
    }
    if (companyId == null) {
      await prefs.remove(_storageKey);
    } else {
      await prefs.setInt(_storageKey, companyId);
    }
  }
}
