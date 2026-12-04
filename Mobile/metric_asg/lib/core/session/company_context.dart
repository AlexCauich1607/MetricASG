import 'dart:async';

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
  int _selectionGeneration = 0;
  int _prefsEpoch = 0;
  Future<void> _prefsChain = Future<void>.value();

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
    final userId = auth.user?.id;
    final currentRevision = state.contextRevision;

    state = state.copyWith(loading: true, clearErrorMessage: true);

    try {
      final response = await apiClient.get<List<dynamic>>(
        '/api/companies/me/memberships',
        cancelToken: cancelToken,
      );

      final currentAuth = _ref.read(authStateProvider);
      if (!mounted ||
          loadGen != _loadGeneration ||
          apiClient.authGeneration != authGen ||
          currentAuth.user?.id != userId ||
          state.contextRevision != currentRevision ||
          !currentAuth.isAuthenticated) {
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

      final prefsEpoch = ++_prefsEpoch;
      await _persistSelectedCompanyId(
        nextSelectedId,
        expectedEpoch: prefsEpoch,
        isStillValid: () {
          final authNow = _ref.read(authStateProvider);
          return mounted &&
              loadGen == _loadGeneration &&
              apiClient.authGeneration == authGen &&
              authNow.user?.id == userId &&
              state.contextRevision == currentRevision &&
              authNow.isAuthenticated;
        },
      );
      final authAfterPrefs = _ref.read(authStateProvider);
      if (!mounted ||
          loadGen != _loadGeneration ||
          apiClient.authGeneration != authGen ||
          authAfterPrefs.user?.id != userId ||
          state.contextRevision != currentRevision ||
          !authAfterPrefs.isAuthenticated) {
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
      final authNow = _ref.read(authStateProvider);
      if (e.isCancelled ||
          !mounted ||
          loadGen != _loadGeneration ||
          apiClient.authGeneration != authGen ||
          authNow.user?.id != userId ||
          state.contextRevision != currentRevision ||
          !authNow.isAuthenticated) {
        return;
      }
      state = state.copyWith(loading: false, errorMessage: e.message);
    } catch (_) {
      final authNow = _ref.read(authStateProvider);
      if (!mounted ||
          loadGen != _loadGeneration ||
          apiClient.authGeneration != authGen ||
          authNow.user?.id != userId ||
          state.contextRevision != currentRevision ||
          !authNow.isAuthenticated) {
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
    final auth = _ref.read(authStateProvider);
    if (!auth.isAuthenticated || state.lockedByEvaluation) {
      return false;
    }
    if (state.selectedCompanyId == companyId) {
      return true;
    }
    final exists = state.memberships.any((m) => m.companyId == companyId);
    if (!exists) {
      return false;
    }

    final apiClient = _ref.read(apiClientProvider);
    final authGen = apiClient.authGeneration;
    final userId = auth.user?.id;
    final previousCompanyId = state.selectedCompanyId;
    final expectedRev = state.contextRevision;
    final selGen = ++_selectionGeneration;
    final prefsEpoch = ++_prefsEpoch;

    apiClient.cancelAllPending('Company context switched');
    final persisted = await _persistSelectedCompanyId(
      companyId,
      expectedEpoch: prefsEpoch,
      isStillValid: () {
        final authNow = _ref.read(authStateProvider);
        return mounted &&
            authNow.isAuthenticated &&
            authNow.user?.id == userId &&
            apiClient.authGeneration == authGen &&
            _selectionGeneration == selGen &&
            state.contextRevision == expectedRev &&
            !state.lockedByEvaluation;
      },
    );

    final authAfter = _ref.read(authStateProvider);
    if (!mounted ||
        !authAfter.isAuthenticated ||
        authAfter.user?.id != userId ||
        apiClient.authGeneration != authGen ||
        _selectionGeneration != selGen ||
        state.contextRevision != expectedRev) {
      return false;
    }

    if (state.lockedByEvaluation) {
      if (persisted) {
        final compEpoch = ++_prefsEpoch;
        await _persistSelectedCompanyId(
          previousCompanyId,
          expectedEpoch: compEpoch,
          isStillValid: () {
            final authNow = _ref.read(authStateProvider);
            return mounted &&
                authNow.isAuthenticated &&
                authNow.user?.id == userId &&
                apiClient.authGeneration == authGen &&
                _selectionGeneration == selGen &&
                state.contextRevision == expectedRev;
          },
        );
      }
      return false;
    }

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
    ++_loadGeneration;
    ++_selectionGeneration;
    final prefsEpoch = ++_prefsEpoch;
    state = CompanyContextState(contextRevision: state.contextRevision + 1);
    await _persistSelectedCompanyId(null, expectedEpoch: prefsEpoch);
  }

  Future<bool> _persistSelectedCompanyId(
    int? companyId, {
    required int expectedEpoch,
    bool Function()? isStillValid,
  }) {
    final completer = Completer<bool>();
    _prefsChain = _prefsChain.then((_) async {
      try {
        if (!mounted ||
            _prefsEpoch != expectedEpoch ||
            (isStillValid != null && !isStillValid())) {
          if (!completer.isCompleted) completer.complete(false);
          return;
        }
        final prefs = _ref.read(sharedPreferencesProvider);
        if (prefs != null) {
          if (companyId == null) {
            await prefs.remove(_storageKey);
          } else {
            await prefs.setInt(_storageKey, companyId);
          }
        }
        if (!completer.isCompleted) completer.complete(true);
      } catch (e, st) {
        if (!completer.isCompleted) completer.completeError(e, st);
      }
    });
    return completer.future;
  }
}
