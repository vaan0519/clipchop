@Timeout(Duration(minutes: 15))
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:webview_flutter/webview_flutter.dart';

// IMPORTANT: Replace with the actual import path to your main.dart if different
import 'package:clipchop/main.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  // ==========================================
  // HELPER FUNCTIONS
  // ==========================================

  Future<void> pumpUntilReady(WidgetTester tester) async {
    await tester.pumpWidget(const ClipchopApp());
    await tester.pumpAndSettle();
  }

  Future<void> safeTap(WidgetTester tester, Finder finder, {bool warnIfMissed = false}) async {
    final target = finder.first;
    await tester.ensureVisible(target);
    await tester.pumpAndSettle();
    await tester.tap(target, warnIfMissed: warnIfMissed);
  }

  // ==========================================
  // THE TEST
  // ==========================================

  testWidgets('Template Battle-Tester: Validates All 81 Presets', (WidgetTester tester) async {
    await pumpUntilReady(tester);
/*
    final Map<String, List<String>> templateLibrary = {
      //'Charts & Data': ['Bar Chart', 'Line Chart', 'Pie Chart', 'Donut Chart', 'Area Chart', 'Progress Bars', 'Stat Counter', 'Comparison Chart', 'Circular Progress'],
      //'Text': ['Animated Text', 'Bounce Text', 'Bubble Pop Text', 'Floating Text Chip', 'Glitch Text', 'Popping Scale Text', 'Pulsing Text', 'Slide Text', 'Typewriter Subtitle'],
      //'Content Animation': [ /*'Animated List', 'Card Flip', 'Countdown Timer', */'Notification Pop', 'Particle Explosion', 'Progress Steps', 'Rotating Carousel', 'Sound Wave', 'Text Highlight'],
      //'Background': ['Bokeh Circles', 'Geometric Patterns', 'Gradient Shift', 'Grid Pulse', 'Liquid Wave', 'Matrix Rain', 'Noise Grain', 'Pixel Transition', 'Starfield'],
      'Cinematic': [/*'Camera Shake',*/ 'Film Burn', 'Ken Burns'/*, 'Letterbox Reveal', 'Parallax Pan', 'Spotlight Reveal', 'Vignette Pulse', 'Whip Pan', 'Zoom Pulse'*/],
      'Transition': ['Blinds Transition', 'Clock Wipe', 'Cross Dissolve', 'Fade Through Black', 'Iris Transition', 'Morph Transition', 'Push Transition', 'Slide Wipe', 'Zoom Through'],
      'Logo & Branding': ['Logo Blur Reveal', 'Logo Bounce Drop', 'Logo Fade Reveal', 'Logo Glitch Reveal', 'Logo Scale Rotate', 'Logo Spin Reveal', 'Logo Split Reveal', 'Logo Stroke Draw', 'Logo Typewriter'],
      'Intro & Outro': ['Chapter Title', 'Cinematic Title Intro', 'Countdown Intro', 'Credits Roll', 'End Card', 'Lower Third', 'Quote Card', 'Subscribe Reminder', 'Title Split'],
      'Image & Media': ['Gallery Grid', 'Image Carousel', 'Image Comparison Slider', 'Image Zoom Reveal', 'Masonry Gallery', 'Photo Stack', 'Picture in Picture', 'Polaroid Frame', 'Split Screen'],
    };

 */



    final Map<String, List<String>> templateLibrary = {
      'Charts & Data': ['Bar Chart', 'Line Chart', 'Pie Chart', 'Donut Chart', 'Area Chart', 'Progress Bars', 'Stat Counter', 'Comparison Chart', 'Circular Progress'],
      'Text': ['Animated Text', 'Bounce Text', 'Bubble Pop Text', 'Floating Text Chip', 'Glitch Text', 'Popping Scale Text', 'Pulsing Text', 'Slide Text', 'Typewriter Subtitle'],
      'Content Animation': [ 'Animated List', 'Card Flip', 'Countdown Timer', 'Notification Pop', 'Particle Explosion', 'Progress Steps', 'Rotating Carousel', 'Sound Wave', 'Text Highlight'],
      'Background': ['Bokeh Circles', 'Geometric Patterns', 'Gradient Shift', 'Grid Pulse', 'Liquid Wave', 'Matrix Rain', 'Noise Grain', 'Pixel Transition', 'Starfield'],
      'Cinematic': ['Camera Shake', 'Film Burn', 'Ken Burns', 'Letterbox Reveal', 'Parallax Pan', 'Spotlight Reveal', 'Vignette Pulse', 'Whip Pan', 'Zoom Pulse'],
      'Transition': ['Blinds Transition', 'Clock Wipe', 'Cross Dissolve', 'Fade Through Black', 'Iris Transition', 'Morph Transition', 'Push Transition', 'Slide Wipe', 'Zoom Through'],
      'Logo & Branding': ['Logo Blur Reveal', 'Logo Bounce Drop', 'Logo Fade Reveal', 'Logo Glitch Reveal', 'Logo Scale Rotate', 'Logo Spin Reveal', 'Logo Split Reveal', 'Logo Stroke Draw', 'Logo Typewriter'],
      'Intro & Outro': ['Chapter Title', 'Cinematic Title Intro', 'Countdown Intro', 'Credits Roll', 'End Card', 'Lower Third', 'Quote Card', 'Subscribe Reminder', 'Title Split'],
      'Image & Media': ['Gallery Grid', 'Image Carousel', 'Image Comparison Slider', 'Image Zoom Reveal', 'Masonry Gallery', 'Photo Stack', 'Picture in Picture', 'Polaroid Frame', 'Split Screen'],
    };


    final List<String> passedTemplates = [];
    final List<String> failedTemplates = [];

    for (final category in templateLibrary.keys) {
      for (final templateName in templateLibrary[category]!) {
        debugPrint('🧪 TESTING TEMPLATE: $category -> $templateName');

        bool currentTemplateFailed = false;
        String currentFailureReason = '';

        try {
          // 1. Create New Video (resets state)
          await safeTap(tester, find.byIcon(Icons.create));
          await tester.pumpAndSettle(const Duration(milliseconds: 300));

          await safeTap(tester, find.text('New Video'));
          await tester.pumpAndSettle(const Duration(milliseconds: 800));

          // 2. Open Library
          await safeTap(tester, find.text('+ PRESETS'));
          await tester.pumpAndSettle(const Duration(milliseconds: 500));

          final scrollable = find.descendant(
            of: find.byType(DraggableScrollableSheet),
            matching: find.byType(Scrollable),
          ).last;

          // 3. Select Category
          final categoryFinder = find.text(category).last;
          await tester.scrollUntilVisible(categoryFinder, 150.0, scrollable: scrollable);
          await safeTap(tester, categoryFinder);
          await tester.pumpAndSettle(const Duration(milliseconds: 500));

          // 4. Select Template
          final templateFinder = find.text(templateName).last;
          await tester.scrollUntilVisible(templateFinder, 100.0, scrollable: scrollable);
          await safeTap(tester, templateFinder);
          await tester.pumpAndSettle(const Duration(milliseconds: 800));

          // 5. Save the Template Layer
          final checkmarkBtn = find.descendant(
            of: find.byType(LayerEditorSheet),
            matching: find.byIcon(Icons.check),
          );
          await safeTap(tester, checkmarkBtn);

          // 6. Give the WebView time to parse the new code and render
          await tester.pump(const Duration(seconds: 3));





          // ==========================================
          // 7. ROBUST WEBVIEW ERROR INTERROGATION
          // ==========================================

          if (globalTestWebViewController == null) {
            currentTemplateFailed = true;
            currentFailureReason = 'globalTestWebViewController is null. Hook not set in app code.';
          } else {
            try {
              // Wait 2 seconds to guarantee the React bundle finishes rendering/crashing
              await Future.delayed(const Duration(milliseconds: 2000));

              final Object jsResult = await globalTestWebViewController!.runJavaScriptReturningResult('''
                (function() {
                  var rawText = document.body ? document.body.innerText : '';
                  var upperText = rawText.toUpperCase();
                  var rawHtml = document.body ? document.body.innerHTML : '';
                  
                  // 1. Case-insensitive check for custom and standard errors
                  var hasErrorText = upperText.includes('CRITICAL RENDER ERROR') || 
                                     upperText.includes('REFERENCEERROR') || 
                                     upperText.includes('TYPEERROR') || 
                                     upperText.includes('SYNTAXERROR') || 
                                     upperText.includes('MINIFIED REACT ERROR') ||
                                     upperText.includes('UNCAUGHT') ||
                                     upperText.includes('ERROR:');

                  // 2. Check for standard React/Remotion error overlays
                  var hasErrorElement = document.querySelector('iframe[src*="error"]') !== null ||
                                        rawHtml.includes('react-error-boundary') ||
                                        rawHtml.includes('__react-error-overlay');

                  if (hasErrorText || hasErrorElement) {
                    // Grab the first 80 characters of the screen text to log exactly what failed
                    var errorSnippet = rawText.substring(0, 80).replace(/\\n/g, ' ').trim();
                    return "ERROR_FOUND: " + errorSnippet;
                  }
                  return "CLEAN";
                })();
              ''');

              final resultStr = jsResult.toString();

              if (resultStr.contains('ERROR_FOUND')) {
                currentTemplateFailed = true;
                // This will now print the EXACT error message from the screen into your logs!
                currentFailureReason = 'WebView Screen Error: ${resultStr.replaceAll('ERROR_FOUND: ', '')}';
              }
            } catch (e) {
              debugPrint('⚠️ Warning: JS execution failed for $templateName - $e');
            }
          }


          // ==========================================
          // 8. Open Timeline Panel to verify UI state
          await safeTap(tester, find.textContaining('fps'));
          await tester.pump(const Duration(milliseconds: 600));

          if (find.text(templateName).evaluate().isEmpty) {
            currentTemplateFailed = true;
            currentFailureReason = currentFailureReason.isEmpty
                ? 'Failed to appear in UI Timeline Layers list'
                : '$currentFailureReason & Missing from Timeline';
          }

          // Close Timeline to reset UI state
          await safeTap(tester, find.textContaining('fps'));
          await tester.pump(const Duration(milliseconds: 600));

        } catch (e) {
          // Catches Flutter UI interaction errors (like scrolling/tapping fails)
          currentTemplateFailed = true;
          currentFailureReason = 'UI Interaction Exception: $e';
        }

        // ==========================================
        // 9. LOG RESULTS FOR THIS TEMPLATE
        // ==========================================
        if (currentTemplateFailed) {
          final errorLog = '[$category] $templateName -> $currentFailureReason';
          failedTemplates.add(errorLog);
          debugPrint('❌ FAILED: $templateName');
        } else {
          passedTemplates.add('[$category] $templateName');
          debugPrint('✅ PASSED: $templateName');
        }
      }
    }

    // ==========================================
    // 10. FINAL REPORT & TEST RESOLUTION
    // ==========================================
    debugPrint('\n======================================================');
    debugPrint('🚀 TEMPLATE BATTLE-TESTER SUMMARY');
    debugPrint('======================================================');
    debugPrint('✅ PASSED: ${passedTemplates.length} / 81');
    debugPrint('❌ FAILED: ${failedTemplates.length} / 81');
    debugPrint('======================================================\n');

    if (failedTemplates.isNotEmpty) {
      debugPrint('🚨 DETAILS OF FAILED TEMPLATES:');
      for (var failure in failedTemplates) {
        debugPrint('  - $failure');
      }
      debugPrint('\n');

      // Physically fail the test so CI/CD pipelines register the failure
      fail('${failedTemplates.length} templates failed validation. See logs above for details.');
    }
  });
}