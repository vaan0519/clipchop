
PROMPT FOR SMALL CHANGES:
DONE:
1. Move template button up
2. Add layer screen requires a close/cancel button too. On clicking back it should cancel by detault instead of save.
5. Hide move ayer up and down button in code section.
7. Layers and code tab buttons are ugly.
8. Add long press delete button for videos in Open from library
9. Add button for templates along with Open. Keep templates in Open screen list. When a template is clicked then its duplicate/copy video should be created in Open from library screen
6. URL preserve and download locally and use media?
5. Import/export
1. Add stock media in Audio/video/image (TBDDDD DONE except audio, and image/video use pexels only)
Video setup screen: Clicking a reolsutiion is not changing text field immediately.
12. Video/image/audio download window layout should be better (upload, stock, search first, then edit layer screen should be opened) (DONE for first time media layer is created)


3. Show icon along with templates in list in select template screen
10. Create video templates
11. Media editing like crop, clip etc. SEE BELOW
      Media editing features:
	Video: crop, volume/mute, playback speed, position (DONE), fill/cover/contain (DONE?), filter, border radius, brightness, Enter/Exit animations?
	Text: Font family, weight, size (DONE), spacing, alignment, position (DONE), Enter/Exit animations, color, background
	Image: crop, Enter/Exit animations, 3d layouts, position (DONE) etc

      Media recorder?

Entry/exit animations/transitions


Move layer name to top in blue in edit/add layer screen

AUDIO:
	Added TTS tab
	Add stock tab (Spotify or some API?)
	Make it so that code has the details of whether audio is stock/TTS (and details like link/text) so the code is portable and the app auto fetches/creates from stock/tts text when a project is imported, or any asset is missing.
VIDEO/AUDIO/IMAGE:
	Crop, clip etc (need these details in code too for portability)

	
	
	
EXTRA:
2. Gifs stickers?
3. Subtitles?
5. Mute layer
6. Text to speech (for audio/script) and speech to text (for text)
4. RENDER



LATER:
4. BG field?





BUGS:
1. Upon changing rotation/size while code editor is open, change is not reflected (only after changing to layer and back its reflated in code)
























Ok good. Now next task. Now i want you to rewrite the integration tests to cover these scenarios:
1. OPEN BUTTON (menu with create/pencil icon on top right): Test opening new video, video templates (try opening one template), open library (try opening one video), duplicate and verify the output is as expected according to code.
2. TOP BAR: For a new video, test changing video name, video size, length, FPS, height/width and vertical/square/landscape etc buttons and verify the output is as expected according to code
3. ADD LAYER BUTTON (menu with plus icon on composition preview): For this new video, also test adding layers like montage (use test media: ambient_bed.mp3, brand_card.jpg, island_aerial.mp4, space_loop.mp4, tech_bg.mp4), presets (add bar chart), video (use test media), image (use test media), audio (use test media), text, shape and verify the output is as expected according to code
4. ADD/EDIT LAYER SCREEN (opened on clicking layer in timeline editor):
	Test changing fields like name, start, duration, end, color, font size, template source code etc and verify the output is as expected according to code
	Test EDIT VIDEO/IMAGE/AUDIO SCREEN (opened on Edit button click): For added layers with test media above, test editing image/video/audio ie trimming and cropping and verify the output is as expected according to code

5. COMP PREVIEW: Now in this video with multiple layers, test pressing and long pressing layers (and zoom, rotate, delete etc) in comp preview and verify the output is as expected according to code.
6. TIMELINE EDITOR: Now in this video, test long clicking layer and features like move/resize, duplicate, split, move to top, move to bottom and delete layer button functionality and verify the output is as expected according to code.
7. CODE EDITOR: Now in this video, test editing some code (for both template source code ie in template layer edit/add screen, and layer related source code in code tab which is highlighted when a layer is clicked).  and verify the output is as expected according to code.
8.  DOWNLOAD/SAVE BUTTON (top right, to the left of create/pencil button): Now for this video, test ‘Save Download’ for mobile preview setting and verify the output is as expected according to code. 
9. Import/export test (in create/pencil menu): Now for this video, test exporting this project and then importing the exported project and verify both the videos are same, and  the output is as expected according to code. 



/*



_tabController = TabController(length: widget.layerKind == LayerKind.audio ? 4 : 3, vsync: this);

// THE FIX: If there is existing TTS text, jump straight to the Speech tab (index 3)
if (widget.layerKind == LayerKind.audio && widget.initialTtsText != null && widget.initialTtsText!.isNotEmpty) {
  _tabController.index = 3;
}


*/













Ok good. Now new change. In this test you are only testing Video title change and square 1:1 button click. You should test all buttons and all text fields change like width height length fps and verify

    testWidgets('Scenario 2: TOP BAR (Project Settings)', (WidgetTester tester) async {
      await pumpUntilReady(tester);

      await safeTap(tester, find.textContaining('Untitled Video'));

      await pumpUntilFound(tester, find.byType(TextFormField));
      await tester.enterText(find.byType(TextFormField).first, 'My Awesome Video');
      await tester.pump(const Duration(milliseconds: 200));

      await safeTap(tester, find.text('Square 1:1'));

      await tester.tapAt(const Offset(5, 5)); // Close dialog
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.textContaining('My Awesome Video'), findsWidgets);
    });











Ok good. Now new change. In this test you are only testing adding preset layer. I want you to test adding montage layer too (from test media already added in clipchop_media folder). I see adding of text and shape layers is already tested in other tests but add it here too. Leave adding audio video and image for now as that uses file picker:



testWidgets('Scenario 3: ADD LAYER BUTTON', (WidgetTester tester) async {
  await pumpUntilReady(tester);

  await safeTap(tester, find.byIcon(Icons.add));
  await safeTap(tester, find.text('+ PRESETS'));
  await safeTap(tester, find.text('Charts & Data'));
  await safeTap(tester, find.text('Bar Chart'));

  expect(find.text('Bar Chart'), findsWidgets);
});








Ok good. Now new change. In this test you are only testing text layer and only testing changing text content, but not start, duration, end, bg color, opacity, radius, font size/style/color, rotation, scale, x, y, width, height, volume, mute, template source code etc fields. Try testing multiple layers like text and video so all these fields are covered.
testWidgets('Scenario 4: ADD/EDIT LAYER SCREEN', (WidgetTester tester) async {
  await pumpUntilReady(tester);

  // Add the layer
  await safeTap(tester, find.byIcon(Icons.add));
  await safeTap(tester, find.text('+ TEXT'));

  // 🔑 FIX: Wait specifically for the BottomSheet Form Fields to appear
  await pumpUntilFound(tester, find.byType(TextFormField));

  // Edit the text directly inside the newly opened sheet
  await tester.enterText(find.byType(TextFormField).first, 'My Custom Text');
  await tester.pump(const Duration(milliseconds: 500));

  // Close the sheet
  await safeTap(tester, find.byIcon(Icons.check));

  expect(find.textContaining('My Custom Text'), findsWidgets);
});






Ok good. Now new change. In this test you are not testing zoom, rotate and move after long presing a layer:

testWidgets('Scenario 5: COMP PREVIEW (Gestures & Floating Delete)', (WidgetTester tester) async {
  await pumpUntilReady(tester);

  await safeTap(tester, find.byIcon(Icons.add));
  await safeTap(tester, find.text('+ SHAPE'));

  // Close the editor sheet that opens automatically
  await safeTap(tester, find.byIcon(Icons.check));

  // 🔑 FIX: Shape layers render their NAME on canvas if no image/video is present
  final layerVisual = find.textContaining('Shape layer');
  await pumpUntilFound(tester, layerVisual);

  await safeTap(tester, layerVisual); // Select it

  // Physical Long Press
  final center = tester.getCenter(layerVisual.first);
  final gesture = await tester.startGesture(center);
  await tester.pump(const Duration(milliseconds: 800));
  await gesture.up();
  await tester.pump(const Duration(milliseconds: 1000)); // Wait for Edit UI

  await safeTap(tester, find.byIcon(Icons.delete));

  expect(find.textContaining('Shape layer'), findsNothing);
});







In this test you are only testing duplicate. Also test long clicking menu features like move/resize, split, move to top, move to bottom and delete layer button functionality and verify the output is as expected according to code:

testWidgets('Scenario 6: TIMELINE EDITOR', (WidgetTester tester) async {
  await pumpUntilReady(tester);

  // Create a layer so we have something in the timeline
  await safeTap(tester, find.byIcon(Icons.add));
  await safeTap(tester, find.text('+ TEXT'));
  await safeTap(tester, find.byIcon(Icons.check));

  // Open timeline panel
  await safeTap(tester, find.textContaining('fps'));

  final timelineRow = find.byType(TimelineRow);
  await pumpUntilFound(tester, timelineRow);

  // 🔑 Target the top-left of the row to bypass the inner horizontal drag detectors
  final topLeft = tester.getTopLeft(timelineRow.first) + const Offset(20, 20);
  final gesture = await tester.startGesture(topLeft);
  await tester.pump(const Duration(milliseconds: 800)); // Hold to trigger context menu
  await gesture.up();
  await tester.pump(const Duration(milliseconds: 1000));

  await safeTap(tester, find.text('Duplicate'));
  await tester.pump(const Duration(seconds: 1));

  expect(find.byType(TimelineRow), findsNWidgets(2));
});












Ok good. Now new change. In this test you are not doing everything I asked. Test editing some code (for both template source code ie in template layer edit/add screen, and layer related source code in code tab which is highlighted when a layer is clicked).  and verify the output is as expected according to code.


testWidgets('Scenario 7: CODE EDITOR', (WidgetTester tester) async {
  await pumpUntilReady(tester);

  await safeTap(tester, find.textContaining('fps'));
  await safeTap(tester, find.text('CODE'));

  expect(find.byType(CodeEditorPanel), findsWidgets);

  await safeTap(tester, find.byIcon(Icons.fullscreen));
  expect(find.byType(CodeEditorDialog), findsWidgets);

  await safeTap(tester, find.byIcon(Icons.search));

  await pumpUntilFound(tester, find.byType(TextField));
  await tester.enterText(find.byType(TextField).first, '1920');
  await tester.pump(const Duration(milliseconds: 500));

  final dialogSaveBtn = find.descendant(of: find.byType(CodeEditorDialog), matching: find.byIcon(Icons.save));
  await safeTap(tester, dialogSaveBtn);

  await tester.pump(const Duration(seconds: 1));
  expect(find.byType(CodeEditorDialog), findsNothing);
});










Failed templates:



❌ FAILED: Zoom Pulse
❌ FAILED: Parallax Pan
❌ FAILED: Ken Burns
❌ FAILED: Pixel Transition
❌ FAILED: Matrix Rain
❌ FAILED: Sound Wave
❌ FAILED: Particle Explosion





flutter run -d B168C6D7-CBEF-47A0-BE3B-C425E8D17536


flutter test integration_test/template_test.dart -d B168C6D7-CBEF-47A0-BE3B-C425E8D17536




sed -i '' '1s/^/import Foundation\n/' ~/.pub-cache/hosted/pub.dev/easy_video_editor-0.1.6/ios/easy_video_editor/Sources/easy_video_editor/utils/OperationManager.swift





I want to make this app launch ready for android/ios in this state. Whats missing?
And what all changes are needed in code? For example hiding pexels key is still remaining












COMMANDS TO RUN:

	IOS SIMULATOR:
		flutter test integration_test/app_test.dart -d B168C6D7-CBEF-47A0-BE3B-C425E8D17536 --dart-define=PEXELS_API_KEY=IDGLuEISwOpr0pvQk9cvRzWtBlWxgWtLOWH5Rq0m8nQ61QjlYfQBfbhk
		flutter run -d B168C6D7-CBEF-47A0-BE3B-C425E8D17536 --dart-define=PEXELS_API_KEY=IDGLuEISwOpr0pvQk9cvRzWtBlWxgWtLOWH5Rq0m8nQ61QjlYfQBfbhk

	ANDROID PHONE:
		flutter test integration_test/app_test.dart -d CPH2767 --dart-define=PEXELS_API_KEY=IDGLuEISwOpr0pvQk9cvRzWtBlWxgWtLOWH5Rq0m8nQ61QjlYfQBfbhk
		flutter run -d CPH2767 --dart-define=PEXELS_API_KEY=IDGLuEISwOpr0pvQk9cvRzWtBlWxgWtLOWH5Rq0m8nQ61QjlYfQBfbhk











                // 🔑 FIX: Edit button layered directly on top of the preview at bottom right
                if (!_isLoading)
                  Positioned(
                    right: 16,
                    bottom: 16,
                    child: SizedBox(
                      width: 32,  // 👈 Change the button's width here
                      height: 32, // 👈 Change the button's height here
                      child: FloatingActionButton(
                        elevation: 4,
                        backgroundColor: AppColors.surfaceSoft,
                        shape: const CircleBorder(), // Keeps it perfectly round when forced to custom size
                        onPressed: _showMontageSettings,
                        child: const Icon(
                          Icons.tune,
                          color: Colors.white,
                          size: 16, // 👈 Change the actual icon graphic size here
                        ),
                      ),
                    ),
                  ),








COMMAND TO GENERATE ICONS:
flutter pub run flutter_launcher_icons


COMMAND TO RUN:
IOS SIMULATOR: flutter run -d B168C6D7-CBEF-47A0-BE3B-C425E8D17536 --dart-define=PEXELS_API_KEY=IDGLuEISwOpr0pvQk9cvRzWtBlWxgWtLOWH5Rq0m8nQ61QjlYfQBfbhk

ANDROID PHONE: flutter run -d CPH2767 --dart-define=PEXELS_API_KEY=IDGLuEISwOpr0pvQk9cvRzWtBlWxgWtLOWH5Rq0m8nQ61QjlYfQBfbhk