// ClipChop Pro: Google Play subscriptions (monthly, 3-month, yearly), entitlement,
// paywall and feature gating.
//
// Play Console setup this code expects:
//   Subscription product: `clipchop_pro`
//     Base plans: `monthly`, `quarterly` (3 months), `yearly` (auto-renew), `monthly-prepaid` (prepaid, optional per region)
//     Offers (optional): an intro-price offer on `monthly`. No free-trial offers: new users get the in-app 10-day Pro taste instead.
// Prices, currencies, trials and intro prices are all read from Play at runtime.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:in_app_purchase_android/billing_client_wrappers.dart';
import 'package:in_app_purchase_android/in_app_purchase_android.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import 'main.dart' show AppColors;

/// Master switch for subscriptions. Off (default) = the whole app is free: no paywall,
/// no PRO badges, no watermark, no Google Play billing calls.
/// Turn on at build time: flutter build ... --dart-define=SUBSCRIPTIONS_ENABLED=true
const bool kSubscriptionsEnabled = bool.fromEnvironment('SUBSCRIPTIONS_ENABLED', defaultValue: false);

/// Subscription builds only: first-time users get every Pro feature free for this many days
/// before the app starts asking them to subscribe.
const int kProTasteDays = 10;

const String kProSubscriptionId = 'clipchop_pro';
const String kBasePlanMonthly = 'monthly';
const String kBasePlanQuarterly = 'quarterly';
const String kBasePlanYearly = 'yearly';
const String kBasePlanMonthlyPrepaid = 'monthly-prepaid';

const String kAppPackageName = 'com.appdev.clipchop';

// Play requires terms + privacy for subscriptions. Empty = link hidden.
const String kTermsUrl = 'https://github.com/vaan0519/clipchop/blob/main/TERMS.md';
const String kPrivacyUrl = 'https://github.com/vaan0519/clipchop/blob/main/PRIVACY.md';

// Colours come from the app palette, so the paywall follows light/dark mode.
Color get _kAccent => AppColors.primary;
Color get _kSurface => AppColors.surface;
Color get _kSurfaceSoft => AppColors.surfaceSoft;
Color get _kBorder => AppColors.border;
Color get _kMuted => AppColors.textMuted;

// ==========================================
// What is Pro (free tier stays generous)
// ==========================================

/// Video templates that need Pro. Everything else stays free.
const Set<String> kProVideoTemplateIds = {'cinematic-vlog-intro', 'elegant-portfolio-showcase'};

/// Graphics (from the Graphics Library) that need Pro. Everything else stays free.
const Set<String> kProGraphicTypes = {
  'logo-blur-reveal', 'logo-bounce-drop', 'logo-fade-reveal', 'logo-glitch-reveal', 'logo-scale-rotate',
  'logo-spin-reveal', 'logo-split-reveal', 'logo-stroke-draw', 'logo-typewriter',
  'film-burn', 'whip-pan', 'zoom-through', 'morph-transition', 'particle-explosion', 'liquid-wave',
};

/// Auto-caption styles that need Pro.
const Set<String> kProCaptionStyles = {'karaoke', 'minimal'};

/// AI voice presets that need Pro (the 4 headline voices stay free).
const Set<String> kProVoicePresets = {'sassy', 'gamer', 'chill', 'hype', 'creepy', 'robot'};

enum ProFeature { noWatermark, export4k, template, graphic, captionStyle, voice, remix, tasteEnded, general }

extension ProFeatureCopy on ProFeature {
  String get headline => switch (this) {
        ProFeature.noWatermark => 'Remove the watermark',
        ProFeature.export4k => 'Export in 4K',
        ProFeature.template => 'Unlock all templates',
        ProFeature.graphic => 'Unlock premium graphics',
        ProFeature.captionStyle => 'Unlock all caption styles',
        ProFeature.voice => 'Unlock all AI voices',
        ProFeature.remix => 'Remix your media in one go',
        ProFeature.tasteEnded => 'Your $kProTasteDays free Pro days are over. Keep Pro?',
        ProFeature.general => 'Get ClipChop Pro',
      };
}

// ==========================================
// Entitlement service
// ==========================================

class ProPlan {
  ProPlan({required this.id, required this.product, required this.recurringPrice, required this.recurringMicros, required this.currency, required this.isPrepaid, this.trialLabel, this.introLabel});

  final String id; // basePlanId
  final ProductDetails product;
  final String recurringPrice;
  final int recurringMicros;
  final String currency;
  final bool isPrepaid;

  /// Billing period length in months.
  int get months => id == kBasePlanYearly ? 12 : id == kBasePlanQuarterly ? 3 : 1;
  String get periodLabel => switch (months) { 12 => 'year', 3 => '3 months', _ => 'month' };
  final String? trialLabel; // e.g. "7-day free trial"
  final String? introLabel; // e.g. "First month €1.99"
}

class ProService with WidgetsBindingObserver {
  ProService._();
  static final ProService instance = ProService._();

  static const String _cacheKey = 'clipchop_pro_active_v1';
  static const String _tasteStartKey = 'clipchop_pro_taste_started_v1';
  static const String _tasteEndPromptedKey = 'clipchop_pro_taste_end_prompted_v1';

  /// True when Pro features are unlocked: an active subscription, or the first-days Pro taste.
  /// With subscriptions disabled everyone is treated as Pro, so every feature is unlocked.
  final ValueNotifier<bool> isProNotifier = ValueNotifier<bool>(!kSubscriptionsEnabled);
  bool get isPro => isProNotifier.value;

  /// True only for a paid, active subscription (not the free taste).
  final ValueNotifier<bool> subscribedNotifier = ValueNotifier<bool>(false);
  bool get isSubscribed => subscribedNotifier.value;

  DateTime? _tasteEndsAt;
  Timer? _tasteTimer;
  bool get inTaste => kSubscriptionsEnabled && !isSubscribed && _tasteEndsAt != null && DateTime.now().isBefore(_tasteEndsAt!);
  int get tasteDaysLeft => !inTaste ? 0 : (_tasteEndsAt!.difference(DateTime.now()).inHours / 24).ceil();

  final InAppPurchase _iap = InAppPurchase.instance;
  StreamSubscription<List<PurchaseDetails>>? _sub;
  bool _initialized = false;
  bool storeAvailable = false;
  List<ProPlan> plans = [];
  Completer<bool>? _pendingPurchase;
  String? lastError;

  Future<void> init() async {
    if (_initialized) return;
    _initialized = true;
    if (!kSubscriptionsEnabled) return; // app is completely free: skip billing entirely
    try {
      final prefs = await SharedPreferences.getInstance();
      subscribedNotifier.value = prefs.getBool(_cacheKey) ?? false; // works offline
      // First launch starts the Pro taste.
      var startMs = prefs.getInt(_tasteStartKey);
      if (startMs == null) {
        startMs = DateTime.now().millisecondsSinceEpoch;
        await prefs.setInt(_tasteStartKey, startMs);
      }
      _tasteEndsAt = DateTime.fromMillisecondsSinceEpoch(startMs).add(const Duration(days: kProTasteDays));
    } catch (_) {}
    _recompute();
    try {
      _sub = _iap.purchaseStream.listen(_onPurchases, onError: (_) {});
      WidgetsBinding.instance.addObserver(this);
      storeAvailable = await _iap.isAvailable();
      if (storeAvailable) {
        await refreshEntitlement();
        unawaited(loadPlans());
      }
    } catch (_) {}
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Picks up renewals, cancellations, refunds and purchases made in the Play Store app.
    if (state != AppLifecycleState.resumed) return;
    _recompute(); // the Pro taste may have ended while the app was in the background
    if (storeAvailable) unawaited(refreshEntitlement());
  }

  void _recompute() {
    if (!kSubscriptionsEnabled) return;
    final unlocked = isSubscribed || inTaste;
    if (isProNotifier.value != unlocked) isProNotifier.value = unlocked;
    // Lock Pro features at the exact moment the taste ends, even if the app stays open.
    _tasteTimer?.cancel();
    if (inTaste) _tasteTimer = Timer(_tasteEndsAt!.difference(DateTime.now()) + const Duration(seconds: 1), _recompute);
  }

  /// True once, the first time the app is opened after the Pro taste ended without a subscription.
  Future<bool> consumeTasteEndedPrompt() async {
    if (!kSubscriptionsEnabled || isSubscribed || _tasteEndsAt == null || inTaste) return false;
    try {
      final prefs = await SharedPreferences.getInstance();
      if (prefs.getBool(_tasteEndPromptedKey) ?? false) return false;
      await prefs.setBool(_tasteEndPromptedKey, true);
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<void> _setPro(bool value) async {
    if (subscribedNotifier.value != value) subscribedNotifier.value = value;
    _recompute();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_cacheKey, value);
    } catch (_) {}
  }

  /// Asks Play which purchases the user currently owns (active subscriptions).
  Future<void> refreshEntitlement() async {
    try {
      final addition = _iap.getPlatformAddition<InAppPurchaseAndroidPlatformAddition>();
      final response = await addition.queryPastPurchases();
      if (response.error != null) return; // keep cached value when offline
      bool active = false;
      for (final p in response.pastPurchases) {
        if (p.productID != kProSubscriptionId) continue;
        if (p.billingClientPurchase.purchaseState != PurchaseStateWrapper.purchased) continue;
        active = true;
        // Play refunds purchases that aren't acknowledged within 3 days.
        if (!p.billingClientPurchase.isAcknowledged) {
          try { await _iap.completePurchase(p); } catch (_) {}
        }
      }
      await _setPro(active);
    } catch (_) {}
  }

  Future<void> loadPlans() async {
    try {
      final response = await _iap.queryProductDetails({kProSubscriptionId});
      final byPlan = <String, ProPlan>{};
      for (final pd in response.productDetails) {
        if (pd is! GooglePlayProductDetails || pd.subscriptionIndex == null) continue;
        final offers = pd.productDetails.subscriptionOfferDetails;
        if (offers == null || pd.subscriptionIndex! >= offers.length) continue;
        final offer = offers[pd.subscriptionIndex!];
        final phases = offer.pricingPhases;
        if (phases.isEmpty) continue;
        final recurring = phases.last;
        String? trial;
        String? intro;
        for (final phase in phases.take(phases.length - 1)) {
          if (phase.priceAmountMicros == 0) {
            trial ??= '${_periodLabel(phase.billingPeriod, phase.billingCycleCount)} free trial';
          } else {
            intro ??= '${_introPrefix(phase.billingPeriod, phase.billingCycleCount)} ${phase.formattedPrice}';
          }
        }
        final plan = ProPlan(
          id: offer.basePlanId, product: pd, recurringPrice: recurring.formattedPrice, recurringMicros: recurring.priceAmountMicros,
          currency: recurring.priceCurrencyCode, isPrepaid: offer.basePlanId == kBasePlanMonthlyPrepaid,
          trialLabel: trial, introLabel: intro,
        );
        // Play only returns offers the user is eligible for. Prefer an offer (trial/intro) over the plain base plan.
        final existing = byPlan[offer.basePlanId];
        final hasDeal = trial != null || intro != null;
        if (existing == null || (hasDeal && existing.trialLabel == null && existing.introLabel == null)) {
          byPlan[offer.basePlanId] = plan;
        }
      }
      plans = [
        // The prepaid 1-month pass is hidden for now to keep the paywall to three plans.
        for (final id in [kBasePlanYearly, kBasePlanQuarterly, kBasePlanMonthly])
          if (byPlan[id] != null) byPlan[id]!,
      ];
    } catch (_) {}
  }

  ProPlan? plan(String id) => plans.where((p) => p.id == id).firstOrNull;

  /// Percentage saved by a longer plan versus paying monthly (same currency only).
  int? savingsPercent(ProPlan p) {
    final m = plan(kBasePlanMonthly);
    if (p.months <= 1 || m == null || p.currency != m.currency || m.recurringMicros <= 0) return null;
    final pct = (100 * (1 - p.recurringMicros / (m.recurringMicros * p.months))).round();
    return pct > 0 ? pct : null;
  }

  /// Starts the Google Play purchase sheet. Completes with true once Pro is active.
  Future<bool> buy(ProPlan plan) async {
    lastError = null;
    if (_pendingPurchase != null && !_pendingPurchase!.isCompleted) _pendingPurchase!.complete(false);
    final completer = Completer<bool>();
    _pendingPurchase = completer;
    try {
      final started = await _iap.buyNonConsumable(purchaseParam: GooglePlayPurchaseParam(productDetails: plan.product));
      if (!started) return false;
    } catch (_) {
      lastError = 'Couldn\'t open Google Play. Please try again.';
      if (!completer.isCompleted) completer.complete(false);
    }
    return completer.future;
  }

  Future<bool> restore() async {
    await refreshEntitlement();
    return isSubscribed;
  }

  Future<void> _onPurchases(List<PurchaseDetails> purchases) async {
    for (final p in purchases) {
      final isOurs = p.productID == kProSubscriptionId;
      switch (p.status) {
        case PurchaseStatus.purchased:
        case PurchaseStatus.restored:
          if (isOurs) await _setPro(true);
          if (p.pendingCompletePurchase) {
            try { await _iap.completePurchase(p); } catch (_) {}
          }
          if (isOurs) _finishPending(true);
          break;
        case PurchaseStatus.error:
          lastError = 'Purchase didn\'t go through. Please try again.';
          if (p.pendingCompletePurchase) {
            try { await _iap.completePurchase(p); } catch (_) {}
          }
          _finishPending(false);
          break;
        case PurchaseStatus.canceled:
          _finishPending(false);
          break;
        case PurchaseStatus.pending:
          // e.g. cash / slow payment methods: Pro activates automatically when Play confirms.
          lastError = 'Payment pending. Pro unlocks automatically as soon as Google Play confirms it.';
          _finishPending(false);
          break;
      }
    }
  }

  void _finishPending(bool success) {
    final c = _pendingPurchase;
    if (c != null && !c.isCompleted) c.complete(success);
  }

  Future<void> openManageSubscriptions() async {
    final uri = Uri.parse('https://play.google.com/store/account/subscriptions?sku=$kProSubscriptionId&package=$kAppPackageName');
    try { await launchUrl(uri, mode: LaunchMode.externalApplication); } catch (_) {}
  }

  void dispose() {
    _sub?.cancel();
    _tasteTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
  }

  static String _periodLabel(String iso, int cycles) {
    final m = RegExp(r'^P(\d+)([DWMY])$').firstMatch(iso);
    if (m == null) return 'Free';
    var n = int.parse(m.group(1)!) * (cycles > 0 ? cycles : 1);
    var unit = m.group(2)!;
    if (unit == 'W') { n *= 7; unit = 'D'; }
    return switch (unit) { 'D' => '$n-day', 'M' => '$n-month', _ => '$n-year' };
  }

  static String _introPrefix(String iso, int cycles) {
    final m = RegExp(r'^P(\d+)([DWMY])$').firstMatch(iso);
    if (m == null) return 'Intro price';
    final total = int.parse(m.group(1)!) * (cycles > 0 ? cycles : 1);
    final unit = switch (m.group(2)!) { 'D' => 'day', 'W' => 'week', 'M' => 'month', _ => 'year' };
    return total == 1 ? 'First $unit' : 'First $total ${unit}s';
  }
}

// ==========================================
// Gate: one call at the point of need
// ==========================================

class ProGate {
  /// Returns true if the user has Pro. Otherwise shows the paywall and returns
  /// true as soon as the purchase completes, so the caller can carry on with
  /// the action the user tapped (no second tap needed).
  static Future<bool> ensure(BuildContext context, ProFeature feature) async {
    if (!kSubscriptionsEnabled || ProService.instance.isPro) return true;
    final result = await showProPaywall(context, feature: feature);
    return result || ProService.instance.isPro;
  }
}

Future<bool> showProPaywall(BuildContext context, {ProFeature feature = ProFeature.general}) async {
  if (!kSubscriptionsEnabled) return true;
  final result = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (_) => _ProPaywall(feature: feature),
  );
  return result ?? false;
}

class _ProPaywall extends StatefulWidget {
  const _ProPaywall({required this.feature});
  final ProFeature feature;

  @override
  State<_ProPaywall> createState() => _ProPaywallState();
}

class _ProPaywallState extends State<_ProPaywall> {
  final ProService _pro = ProService.instance;
  String? _selected;
  bool _loading = false;
  bool _buying = false;
  bool _success = false;
  String? _message;

  @override
  void initState() {
    super.initState();
    if (_pro.plans.isNotEmpty) {
      _selected = (_pro.plan(kBasePlanYearly) ?? _pro.plans.first).id;
    } else {
      _loading = true;
      WidgetsBinding.instance.addPostFrameCallback((_) => _ensurePlans());
    }
  }

  Future<void> _ensurePlans() async {
    if (_pro.plans.isNotEmpty) { _selectDefault(); return; }
    setState(() => _loading = true);
    if (!_pro.storeAvailable) {
      try { _pro.storeAvailable = await InAppPurchase.instance.isAvailable(); } catch (_) {}
    }
    if (_pro.storeAvailable) await _pro.loadPlans();
    if (!mounted) return;
    setState(() => _loading = false);
    _selectDefault();
  }

  void _selectDefault() {
    if (!mounted) return;
    setState(() => _selected ??= (_pro.plan(kBasePlanYearly) ?? _pro.plans.firstOrNull)?.id);
  }

  Future<void> _buy() async {
    final plan = _selected == null ? null : _pro.plan(_selected!);
    if (plan == null || _buying) return;
    setState(() { _buying = true; _message = null; });
    final ok = await _pro.buy(plan);
    if (!mounted) return;
    if (ok || _pro.isSubscribed) {
      setState(() { _buying = false; _success = true; });
      await Future.delayed(const Duration(milliseconds: 900));
      if (mounted) Navigator.of(context).pop(true);
    } else {
      setState(() { _buying = false; _message = _pro.lastError; });
    }
  }

  Future<void> _restore() async {
    setState(() { _buying = true; _message = null; });
    final ok = await _pro.restore();
    if (!mounted) return;
    if (ok) {
      setState(() { _buying = false; _success = true; });
      await Future.delayed(const Duration(milliseconds: 700));
      if (mounted) Navigator.of(context).pop(true);
    } else {
      setState(() { _buying = false; _message = 'No active ClipChop Pro purchase found on this Google account.'; });
    }
  }

  String _ctaLabel(ProPlan? plan) {
    if (plan == null) return 'Continue';
    if (plan.trialLabel != null) return 'Start ${plan.trialLabel}';
    return 'Continue · ${plan.recurringPrice}';
  }

  String _finePrint(ProPlan? plan) {
    if (plan == null) return '';
    if (plan.isPrepaid) return 'One month of Pro. Doesn\'t renew automatically.';
    final period = plan.periodLabel;
    if (plan.trialLabel != null) return 'Free for the trial, then ${plan.recurringPrice}/$period. Cancel anytime in Google Play before the trial ends and you won\'t be charged.';
    if (plan.introLabel != null) return '${plan.introLabel}, then ${plan.recurringPrice}/$period. Renews automatically. Cancel anytime in Google Play.';
    return 'Renews automatically at ${plan.recurringPrice}/$period. Cancel anytime in Google Play.';
  }

  @override
  Widget build(BuildContext context) {
    final selectedPlan = _selected == null ? null : _pro.plan(_selected!);
    return Container(
      decoration: BoxDecoration(color: _kSurface, borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      padding: EdgeInsets.fromLTRB(20, 12, 20, 16 + MediaQuery.of(context).viewPadding.bottom),
      child: SingleChildScrollView(
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 250),
          child: _success ? _buildSuccess() : _buildOffer(selectedPlan),
        ),
      ),
    );
  }

  Widget _buildSuccess() {
    return Padding(
      key: ValueKey('success'),
      padding: EdgeInsets.symmetric(vertical: 40),
      child: Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Icon(Icons.verified, color: _kAccent, size: 56),
          SizedBox(height: 12),
          Text('You\'re Pro!', style: TextStyle(color: AppColors.text, fontSize: 20, fontWeight: FontWeight.w900)),
          SizedBox(height: 4),
          Text('Picking up where you left off…', style: TextStyle(color: _kMuted, fontSize: 13)),
        ]),
      ),
    );
  }

  Widget _buildOffer(ProPlan? selectedPlan) {
    return Column(
      key: const ValueKey('offer'),
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Center(child: Container(width: 36, height: 4, decoration: BoxDecoration(color: _kBorder, borderRadius: BorderRadius.circular(2)))),
        const SizedBox(height: 14),
        Row(children: [
          const ProBadge(force: true),
          const Spacer(),
          IconButton(onPressed: () => Navigator.of(context).pop(false), icon: Icon(Icons.close, color: _kMuted), visualDensity: VisualDensity.compact),
        ]),
        const SizedBox(height: 6),
        Text(widget.feature.headline, style: TextStyle(color: AppColors.text, fontSize: 22, fontWeight: FontWeight.w900)),
        const SizedBox(height: 12),
        for (final b in const [
          (Icons.water_drop_outlined, 'No watermark on your videos'),
          (Icons.hd_outlined, '4K export'),
          (Icons.auto_awesome_mosaic_outlined, 'All templates & premium graphics'),
          (Icons.closed_caption_outlined, 'All caption styles & AI voices'),
          (Icons.add_photo_alternate_outlined, 'One-tap media remix'),
        ])
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Row(children: [
              Icon(b.$1, color: _kAccent, size: 18),
              const SizedBox(width: 10),
              Expanded(child: Text(b.$2, style: TextStyle(color: AppColors.text, fontSize: 13.5))),
            ]),
          ),
        const SizedBox(height: 12),
        if (_loading)
          Padding(padding: EdgeInsets.symmetric(vertical: 24), child: Center(child: CircularProgressIndicator(color: _kAccent)))
        else if (_pro.plans.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 16),
            child: Column(children: [
              Text('Pro plans aren\'t available right now. Check your connection and Google Play, then try again.', textAlign: TextAlign.center, style: TextStyle(color: _kMuted, fontSize: 13)),
              TextButton(onPressed: _ensurePlans, child: Text('Try again', style: TextStyle(color: _kAccent))),
            ]),
          )
        else
          for (final plan in _pro.plans)
            _PlanTile(
              plan: plan,
              selected: plan.id == _selected,
              badge: _pro.savingsPercent(plan) != null ? 'Save ${_pro.savingsPercent(plan)}%' : (plan.id == kBasePlanYearly ? 'Best value' : null),
              onTap: () => setState(() => _selected = plan.id),
            ),
        if (_message != null) Padding(padding: const EdgeInsets.only(top: 4), child: Text(_message!, textAlign: TextAlign.center, style: const TextStyle(color: Colors.redAccent, fontSize: 12))),
        const SizedBox(height: 10),
        SizedBox(
          height: 52,
          child: ElevatedButton(
            onPressed: selectedPlan == null || _buying ? null : _buy,
            style: ElevatedButton.styleFrom(backgroundColor: _kAccent, foregroundColor: Colors.white, disabledBackgroundColor: _kAccent.withValues(alpha: 0.4), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
            child: _buying
                ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.4, color: Colors.white))
                : Text(_ctaLabel(selectedPlan), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w900)),
          ),
        ),
        const SizedBox(height: 8),
        Text(_finePrint(selectedPlan), textAlign: TextAlign.center, style: TextStyle(color: _kMuted, fontSize: 11, height: 1.35)),
        const SizedBox(height: 4),
        Wrap(
          alignment: WrapAlignment.center,
          children: [
            TextButton(onPressed: _buying ? null : _restore, child: Text('Restore purchase', style: TextStyle(color: _kMuted, fontSize: 12))),
            if (kTermsUrl.isNotEmpty) TextButton(onPressed: () => launchUrl(Uri.parse(kTermsUrl)), child: Text('Terms', style: TextStyle(color: _kMuted, fontSize: 12))),
            if (kPrivacyUrl.isNotEmpty) TextButton(onPressed: () => launchUrl(Uri.parse(kPrivacyUrl)), child: Text('Privacy', style: TextStyle(color: _kMuted, fontSize: 12))),
          ],
        ),
      ],
    );
  }
}

class _PlanTile extends StatelessWidget {
  const _PlanTile({required this.plan, required this.selected, required this.onTap, this.badge});
  final ProPlan plan;
  final bool selected;
  final VoidCallback onTap;
  final String? badge;

  @override
  Widget build(BuildContext context) {
    final title = plan.isPrepaid ? '1-month pass' : switch (plan.months) { 12 => 'Yearly', 3 => '3 months', _ => 'Monthly' };
    final price = plan.months == 1 ? '${plan.recurringPrice}/month' : plan.months == 12 ? '${plan.recurringPrice}/year' : plan.recurringPrice;
    final sub = plan.trialLabel ?? plan.introLabel ?? (plan.isPrepaid ? 'No auto-renewal' : plan.months > 1 && plan.recurringMicros > 0 ? '${_perMonth(plan)} per month' : 'Cancel anytime');
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            color: selected ? _kAccent.withValues(alpha: 0.14) : _kSurfaceSoft,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: selected ? _kAccent : _kBorder, width: selected ? 2 : 1),
          ),
          child: Row(children: [
            Icon(selected ? Icons.radio_button_checked : Icons.radio_button_off, color: selected ? _kAccent : _kMuted, size: 20),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Text(title, style: TextStyle(color: AppColors.text, fontWeight: FontWeight.w800, fontSize: 15)),
                  if (badge != null) ...[
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                      decoration: BoxDecoration(color: _kAccent, borderRadius: BorderRadius.circular(20)),
                      child: Text(badge!, style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w900)),
                    ),
                  ],
                ]),
                const SizedBox(height: 2),
                Text(sub, style: TextStyle(color: _kMuted, fontSize: 12)),
              ]),
            ),
            const SizedBox(width: 8),
            Text(price, style: TextStyle(color: AppColors.text, fontWeight: FontWeight.w800, fontSize: 14)),
          ]),
        ),
      ),
    );
  }

  static String _perMonth(ProPlan plan) {
    // Formats price/months using the price's own symbol placement (e.g. "$3.33", "3,33 €", "₹83").
    final monthly = plan.recurringMicros / plan.months / 1000000;
    final digits = RegExp(r'[\d.,]+').firstMatch(plan.recurringPrice)?.group(0);
    if (digits == null) return '';
    final usesComma = digits.contains(',') && (!digits.contains('.') || digits.lastIndexOf(',') > digits.lastIndexOf('.'));
    final decimals = (plan.recurringMicros % 1000000 == 0 && monthly >= 100) ? 0 : 2;
    var value = monthly.toStringAsFixed(decimals);
    if (usesComma) value = value.replaceAll('.', ',');
    return plan.recurringPrice.replaceFirst(digits, value);
  }
}

// ==========================================
// Small UI pieces
// ==========================================

/// "PRO" pill. Hides itself automatically once the user has Pro (unless [force]).
class ProBadge extends StatelessWidget {
  const ProBadge({this.force = false, this.small = false, super.key});
  final bool force;
  final bool small;

  @override
  Widget build(BuildContext context) {
    // Shown to free users and during the Pro taste (so people learn what Pro includes); hidden for subscribers.
    return ValueListenableBuilder<bool>(
      valueListenable: ProService.instance.subscribedNotifier,
      builder: (context, isSubscribed, _) {
        if (!kSubscriptionsEnabled || (isSubscribed && !force)) return const SizedBox.shrink();
        return Container(
          padding: EdgeInsets.symmetric(horizontal: small ? 5 : 8, vertical: small ? 1 : 3),
          decoration: BoxDecoration(
            gradient: const LinearGradient(colors: [Color(0xFF8B5CF6), Color(0xFFEC4899)]),
            borderRadius: BorderRadius.circular(20),
          ),
          child: Text('PRO', style: TextStyle(color: Colors.white, fontSize: small ? 8 : 10, fontWeight: FontWeight.w900, letterSpacing: 0.6)),
        );
      },
    );
  }
}

/// Watermark drawn into exported frames for free users. Sized relative to the video.
class ExportWatermark extends StatelessWidget {
  const ExportWatermark({required this.stageWidth, required this.stageHeight, super.key});
  final double stageWidth, stageHeight;

  @override
  Widget build(BuildContext context) {
    final base = (stageWidth < stageHeight ? stageWidth : stageHeight);
    final fontSize = (base * 0.035).clamp(6.0, 40.0);
    return Positioned(
      right: base * 0.03,
      bottom: base * 0.03,
      child: IgnorePointer(
        child: Container(
          padding: EdgeInsets.symmetric(horizontal: fontSize * 0.6, vertical: fontSize * 0.3),
          decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.35), borderRadius: BorderRadius.circular(fontSize)),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(Icons.content_cut, color: Colors.white.withValues(alpha: 0.9), size: fontSize * 1.1),
            SizedBox(width: fontSize * 0.3),
            Text('Made with ClipChop', style: TextStyle(color: Colors.white.withValues(alpha: 0.9), fontSize: fontSize, fontWeight: FontWeight.w800)),
          ]),
        ),
      ),
    );
  }
}

/// Side-menu entry: shows Pro status, opens the paywall or Play subscription management.
class ProDrawerTile extends StatelessWidget {
  const ProDrawerTile({super.key});

  @override
  Widget build(BuildContext context) {
    if (!kSubscriptionsEnabled) return const SizedBox.shrink();
    final pro = ProService.instance;
    return ListenableBuilder(
      listenable: Listenable.merge([pro.isProNotifier, pro.subscribedNotifier]),
      builder: (context, _) {
        final subscribed = pro.isSubscribed;
        final days = pro.tasteDaysLeft;
        final subtitle = subscribed
            ? 'Active · Manage subscription'
            : pro.inTaste
                ? 'Free Pro trial · $days ${days == 1 ? 'day' : 'days'} left · Subscribe'
                : 'No watermark, 4K, all templates & voices';
        return ListTile(
          leading: Icon(Icons.workspace_premium, color: _kAccent),
          title: Row(children: [
            Text(subscribed || pro.inTaste ? 'ClipChop Pro' : 'Go Pro', style: TextStyle(color: AppColors.text)),
            const SizedBox(width: 8),
            const ProBadge(force: true, small: true),
          ]),
          subtitle: Text(subtitle, style: TextStyle(color: _kMuted, fontSize: 12)),
          onTap: () => subscribed ? pro.openManageSubscriptions() : showProPaywall(context),
        );
      },
    );
  }
}
