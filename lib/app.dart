import 'package:flutter/material.dart';
import 'package:rautrex_test/core/constants/app_constants.dart';
import 'package:rautrex_test/core/services/notification_service.dart';
import 'package:rautrex_test/core/services/sms_service.dart';
import 'package:rautrex_test/core/theme/app_theme.dart';
import 'package:rautrex_test/data/repositories/transaction_repository.dart';
import 'package:rautrex_test/features/budget/data/budget_repository.dart';
import 'package:rautrex_test/features/home/presentation/screens/home_screen.dart';
import 'package:rautrex_test/features/permissions/data/consent_service.dart';
import 'package:rautrex_test/features/permissions/data/onboarding_service.dart';
import 'package:rautrex_test/features/profile/data/app_lock_service.dart';
import 'package:rautrex_test/features/profile/data/profile_repository.dart';

class RautrexApp extends StatelessWidget {
  final TransactionRepository? repository;
  final SmsService? smsService;
  final NotificationService? notificationService;
  final ProfileRepository? profileRepository;
  final AppLockService? appLockService;
  final OnboardingService? onboardingService;
  final ConsentService? consentService;
  final BudgetRepository? budgetRepository;

  const RautrexApp({
    super.key,
    this.repository,
    this.smsService,
    this.notificationService,
    this.profileRepository,
    this.appLockService,
    this.onboardingService,
    this.consentService,
    this.budgetRepository,
  });

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: AppConstants.appName,
      debugShowCheckedModeBanner: false,
      theme: AppTheme.lightTheme,
      darkTheme: AppTheme.darkTheme,
      themeMode: ThemeMode.system,
      home: HomeScreen(
        repository: repository,
        smsService: smsService,
        notificationService: notificationService,
        profileRepository: profileRepository,
        appLockService: appLockService,
        onboardingService: onboardingService,
        consentService: consentService,
        budgetRepository: budgetRepository,
      ),
    );
  }
}
