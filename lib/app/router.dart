import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../core/permissions/rbac.dart';
import '../features/legal/presentation/consent_gate.dart';
import '../features/onboarding/presentation/welcome_flow.dart';
import 'app.dart';
import '../core/storage/vault.dart';
import '../features/workspaces/navigation/domain/navigation_models.dart';
import '../features/workspaces/presentation/court_registry_screen.dart';
import '../features/workspaces/presentation/registry_screen.dart';
import '../features/workspaces/presentation/vault_home_screen.dart';

NavDestinationId? parseNavDestination(String? code) {
  if (code == null || code.isEmpty) return null;
  for (final id in NavDestinationId.values) {
    if (id.code == code) return id;
  }
  return null;
}

Widget vaultScreenFor(OpenVault open, {NavDestinationId? initialDestination}) {
  if (open.meta.type == VaultType.courtRegistry) {
    return CourtRegistryScreen(
      open: open,
      initialDestination: initialDestination,
    );
  }
  return VaultHomeScreen(
    open: open,
    initialDestination: initialDestination,
  );
}

final GoRouter appRouter = GoRouter(
  routes: [
    GoRoute(
      path: '/',
      builder: (_, __) => Consumer(
        builder: (_, ref, __) => WelcomeGate(
          builder: (openVaultId) => ConsentGate(
            hasExistingData: () async =>
                (await ref.read(serviceProvider).listMeta()).isNotEmpty,
            child: RegistryScreen(openOnStart: openVaultId),
          ),
        ),
      ),
    ),
    GoRoute(
      path: '/vault',
      redirect: (_, state) {
        final extra = state.extra;
        if (extra is! OpenVault || extra.session.isLocked) {
          return '/';
        }
        if (!WorkspaceAccessPolicy.isRoleAllowedInVault(
          role: extra.role,
          vaultTypeCode: extra.meta.type.code,
        )) {
          return '/';
        }
        return null;
      },
      builder: (_, state) => vaultScreenFor(state.extra! as OpenVault),
      routes: [
        GoRoute(
          path: ':section',
          redirect: (_, state) {
            final extra = state.extra;
            if (extra is! OpenVault || extra.session.isLocked) {
              return '/';
            }
            return null;
          },
          builder: (_, state) {
            final open = state.extra! as OpenVault;
            final section = parseNavDestination(state.pathParameters['section']);
            return vaultScreenFor(open, initialDestination: section);
          },
        ),
      ],
    ),
  ],
);
