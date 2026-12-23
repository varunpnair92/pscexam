import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart';
import 'package:get/get.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:psc_exam/math_formula.dart';
import 'package:psc_exam/paletee_bottom_sheet.dart';
import 'package:psc_exam/test_controller.dart';
import 'package:psc_exam/question_model.dart';
import 'package:psc_exam/app_config.dart';
import 'package:psc_exam/ad_controller.dart';

class ExamPage extends StatefulWidget {
  ExamPage({super.key});

  @override
  State<ExamPage> createState() => _ExamPageState();
}

class _ExamPageState extends State<ExamPage> {
  // 🔥 USE EXISTING CONTROLLER
  final TestController controller = Get.find();

  /// 🔹 SCROLL CONTROLLER FOR QUESTION NAVIGATOR
  final ScrollController circleController = ScrollController();

  /// 🔹 SCROLL CONTROLLER & KEYS FOR TOP CATEGORY BAR
  final ScrollController _categoryScrollController = ScrollController();
  final Map<String, GlobalKey> _categoryKeys = {};
  String _lastAutoScrolledCategory = '';

  /// 🔹 PAGE CONTROLLER FOR SWIPE
  late PageController pageController;
  late Worker _worker;
  late Worker _catSelectWorker;
  late Worker _questionsWorker;

  GlobalKey _keyForCategory(String cat) {
    return _categoryKeys.putIfAbsent(cat, () => GlobalKey());
  }

  void _scrollCategoryIntoViewIfChanged() {
    final activeCat = controller.currentQuestionCategory;
    if (activeCat.isEmpty || activeCat == _lastAutoScrolledCategory) return;
    _lastAutoScrolledCategory = activeCat;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final keyCtx = _categoryKeys[activeCat]?.currentContext;
      if (keyCtx != null) {
        Scrollable.ensureVisible(
          keyCtx,
          alignment: 0.5,
          duration: const Duration(milliseconds: 280),
          curve: Curves.easeOutCubic,
        );
      }
    });
  }

  @override
  void initState() {
    super.initState();
    pageController = PageController(initialPage: controller.current.value);

    // Auto-scroll PageView, circle navigator, and top category highlight when current question changes
    _worker = ever(controller.current, (index) {
      if (pageController.hasClients) {
        int listIndex = controller.filteredQuestionIndices.indexOf(index);
        if (listIndex != -1 && pageController.page?.round() != listIndex) {
          pageController.animateToPage(
            listIndex,
            duration: const Duration(milliseconds: 300),
            curve: Curves.easeOutCubic,
          );
        }
      }

      // Auto-scroll the top horizontal Question Navigator
      if (circleController.hasClients) {
        int listIndex = controller.filteredQuestionIndices.indexOf(index);
        if (listIndex != -1) {
          double screenWidth = Get.width;
          double itemWidth = 46.0;
          double targetScroll = (listIndex * itemWidth) - (screenWidth / 2) + (itemWidth / 2);

          circleController.animateTo(
            targetScroll.clamp(0.0, circleController.position.maxScrollExtent),
            duration: const Duration(milliseconds: 300),
            curve: Curves.easeOut,
          );
        }
      }

      _scrollCategoryIntoViewIfChanged();
    });

    _questionsWorker = ever(controller.questions, (_) {
      _lastAutoScrolledCategory = '';
      _scrollCategoryIntoViewIfChanged();
    });

    // Reset PageView if selectedCategory changes externally
    _catSelectWorker = ever(controller.selectedCategory, (_) {
      Future.delayed(const Duration(milliseconds: 50), () {
        if (!mounted) return;
        if (controller.filteredQuestionIndices.isNotEmpty) {
          if (!controller.filteredQuestionIndices.contains(controller.current.value)) {
            controller.current.value = controller.filteredQuestionIndices.first;
          }
          if (pageController.hasClients) {
            final targetPage = controller.filteredQuestionIndices.indexOf(controller.current.value);
            pageController.jumpToPage(targetPage >= 0 ? targetPage : 0);
          }
        }
        _scrollCategoryIntoViewIfChanged();
      });
    });

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _scrollCategoryIntoViewIfChanged();
    });
  }

  @override
  void dispose() {
    _worker.dispose();
    _catSelectWorker.dispose();
    _questionsWorker.dispose();
    pageController.dispose();
    circleController.dispose();
    _categoryScrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final args = Get.arguments;

    // 🔹 STUDY EXAM MODE (questions passed directly)
    if (args is List) {
      controller.loadLocalQuestions(args);
    }
    // 🔹 REAL EXAM MODE (exam id)
    else if (args is Map && args.containsKey('id')) {
      final int examId = args['id'];
      if (args['isBattle'] == true) {
        controller.isBattle.value = true;
      }
      
      // 🔥 ALWAYS RELOAD IF ID MISMATCH OR EMPTY
      if (controller.examId != examId || controller.questions.isEmpty) {
        controller.loadQuestions(examId);
      }
    }
    // 🔹 INVALID DATA
    else if (controller.questions.isEmpty) {
      return const Scaffold(body: Center(child: Text("Loading Exam...")));
    }

    final bool watchAdOnExit = Get.arguments is Map &&
        (Get.arguments['watch_ad_on_exit'] == true ||
            Get.arguments['watch_ad_on_exit'] == 1);

    return PopScope(
      canPop: !controller.isBattle.value && !watchAdOnExit,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (controller.isBattle.value) {
          _confirmExitBattle(context);
        } else if (watchAdOnExit) {
          showDialog(
            context: context,
            builder: (ctx) => AlertDialog(
              title: const Text('Exit Exam'),
              content: const Text('Watch a short ad to exit this exam.'),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(ctx).pop(),
                  child: const Text('Stay'),
                ),
                ElevatedButton(
                  onPressed: () async {
                    Navigator.of(ctx).pop();
                    if (Get.isRegistered<AdController>()) {
                      await AdController.instance.showWatchAdForExit();
                    }
                    Get.back();
                  },
                  child: const Text('Watch Ad & Exit'),
                ),
              ],
            ),
          );
        }
      },
      child: Scaffold(
      backgroundColor: Colors.grey.shade50,
      // 🧠 TOP BAR
      appBar: AppBar(
        automaticallyImplyLeading: false,
        elevation: 0,
        backgroundColor: Colors.white,
        foregroundColor: Colors.black87,
        leading: Obx(
          () => Center(
            child: Text(
              "${controller.filteredQuestionIndices.indexOf(controller.current.value) + 1}/${controller.filteredQuestionIndices.length}",
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: Colors.blueGrey),
            ),
          ),
        ),
        centerTitle: true,
        title: Obx(
          () => Text(
            controller.examTitle.value,
            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
          ),
        ),
        actions: [
          const Icon(Icons.timer_outlined, color: Colors.blueGrey),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Obx(() {
              int sec = controller.remainingSeconds.value;
              int min = sec ~/ 60;
              int s = sec % 60;

              return Center(
                child: Text(
                  "$min:${s.toString().padLeft(2, '0')}",
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: Colors.blueGrey,
                  ),
                ),
              );
            }),
          ),
          Obx(() {
            if (controller.isBattle.value) {
              return IconButton(
                icon: const Icon(Icons.logout_rounded, color: Colors.redAccent, size: 22),
                tooltip: "Submit & Exit",
                onPressed: () => _confirmExitBattle(context),
              );
            }
            return const SizedBox.shrink();
          }),
        ],
      ),

      body: Obx(() {
        if (controller.questions.isEmpty) {
          return const Center(child: CircularProgressIndicator());
        }

        return Column(
          children: [
            /// 🔵 QUESTION NAVIGATOR (CIRCLES)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
              decoration: BoxDecoration(
                color: Colors.white,
                boxShadow: [
                  BoxShadow(color: Colors.black.withOpacity(0.04), blurRadius: 4, offset: const Offset(0, 2)),
                ],
              ),
              child: Column(
                children: [
                   /// 📂 CATEGORY TABS (Manually scrollable + auto-highlights & scrolls on category change)
                   if (controller.categoryMapping.isNotEmpty)
                    Container(
                      height: 48,
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: ScrollConfiguration(
                        behavior: ScrollConfiguration.of(context).copyWith(
                          dragDevices: {
                            PointerDeviceKind.touch,
                            PointerDeviceKind.mouse,
                            PointerDeviceKind.trackpad,
                          },
                        ),
                        child: ListView(
                          controller: _categoryScrollController,
                          physics: const BouncingScrollPhysics(
                            parent: AlwaysScrollableScrollPhysics(),
                          ),
                          scrollDirection: Axis.horizontal,
                          children: [
                            _buildCategoryTab("All"),
                            ...controller.categoryMapping.keys.map((cat) => _buildCategoryTab(cat)),
                          ],
                        ),
                      ),
                    ),
                  
                  SizedBox(
                    height: 55,
                    child: ListView.builder(
                      controller: circleController,
                      scrollDirection: Axis.horizontal,
                      itemCount: controller.filteredQuestionIndices.length,
                      itemBuilder: (context, index) {
                        int realIndex = controller.filteredQuestionIndices[index];
                        return Obx(() {
                          bool isCurrent = realIndex == controller.current.value;
                          bool isMarked = controller.marked.contains(realIndex);
                          String? ans = controller.answers[realIndex];

                          Color color;
                          if (isMarked) {
                            color = Colors.orange;
                          } else if (ans == null || ans.isEmpty) {
                            color = Colors.grey.shade300;
                          } else {
                            color = Colors.green.shade500;
                          }

                          return GestureDetector(
                            onTap: () {
                              controller.current.value = realIndex;
                              controller.saveProgress();
                            },
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 200),
                              width: 38,
                              height: 38,
                              margin: const EdgeInsets.symmetric(horizontal: 4),
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: color,
                                border: isCurrent
                                    ? Border.all(color: Colors.blue.shade600, width: 2.5)
                                    : null,
                                boxShadow: isCurrent 
                                    ? [BoxShadow(color: Colors.blue.withOpacity(0.3), blurRadius: 6)] 
                                    : [],
                              ),
                              child: Center(
                                child: Text(
                                  "${realIndex + 1}",
                                  style: TextStyle(
                                    color: (ans == null || ans.isEmpty) && !isMarked && !isCurrent ? Colors.black54 : Colors.white,
                                    fontWeight: FontWeight.bold,
                                    fontSize: 14,
                                  ),
                                ),
                              ),
                            ),
                          );
                        });
                      },
                    ),
                  ),
                ],
              ),
            ),

            // 🧾 MCQ HEADER
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              color: Colors.grey.shade100,
              child: const Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text("Multiple Choice", style: TextStyle(color: Colors.blueGrey, fontWeight: FontWeight.w600, fontSize: 13)),
                  Text("Marks: +1  -0.33", style: TextStyle(color: Colors.blueGrey, fontWeight: FontWeight.w600, fontSize: 13)),
                ],
              ),
            ),

            // 📄 QUESTION + SWIPEABLE OPTIONS
            Expanded(
              child: PageView.builder(
                controller: pageController,
                itemCount: controller.filteredQuestionIndices.length,
                onPageChanged: (index) {
                  int realIndex = controller.filteredQuestionIndices[index];
                  if (controller.current.value != realIndex) {
                    controller.current.value = realIndex;
                    controller.saveProgress();
                  }
                },
                itemBuilder: (context, index) {
                  int realIndex = controller.filteredQuestionIndices[index];
                  return _buildQuestionCard(controller.questions[realIndex], realIndex);
                },
              ),
            ),

            // 🧭 FIXED NAVIGATION (Next/Previous)
            if (!AppConfig.showNextPreviousOnlyInWeb || kIsWeb)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              decoration: BoxDecoration(
                color: Colors.white,
                boxShadow: [
                  BoxShadow(color: Colors.black.withOpacity(0.06), blurRadius: 10, offset: const Offset(0, -4)),
                ],
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Obx(() {
                    int filteredIndex = controller.filteredQuestionIndices.indexOf(controller.current.value);
                    bool hasPrev = filteredIndex > 0;
                    return TextButton.icon(
                      style: TextButton.styleFrom(
                        backgroundColor: hasPrev ? Colors.blue.shade50 : Colors.grey.shade100,
                        foregroundColor: hasPrev ? Colors.blue.shade700 : Colors.grey.shade400,
                        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                      ),
                      icon: const Icon(Icons.arrow_back_rounded, size: 18),
                      label: const Text("Previous", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                      onPressed: hasPrev ? () {
                         int indexInFilter = controller.filteredQuestionIndices.indexOf(controller.current.value);
                         int prevRealIndex = controller.filteredQuestionIndices[indexInFilter - 1];
                         controller.current.value = prevRealIndex;
                         controller.saveProgress();
                      } : null,
                    );
                  }),
                  Obx(() {
                    bool isLast = !controller.hasNextInExam;
                    return ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: isLast ? Colors.green.shade600 : Colors.blue.shade600,
                        foregroundColor: Colors.white,
                        elevation: 0,
                        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                      ),
                      onPressed: () {
                        if (!isLast) {
                          controller.next();
                        } else {
                           Get.bottomSheet(
                              PaletteBottomSheet(),
                              backgroundColor: Colors.white,
                              isScrollControlled: true,
                           );
                        }
                      },
                      child: Row(
                        children: [
                          Text(isLast ? "Review / Finish" : "Next", style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                          if (!isLast) ...[
                            const SizedBox(width: 6),
                            const Icon(Icons.arrow_forward_rounded, size: 18),
                          ]
                        ],
                      ),
                    );
                  }),
                ],
              ),
            ),
          ],
        );
      }),

      // 🧭 BOTTOM BAR (Marking & Palette)
      bottomNavigationBar: Container(
        color: const Color(0xFF1E293B), // Slate Dark
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 16),
        child: SafeArea(
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: [
              Obx(() {
                bool isMarked = controller.marked.contains(controller.current.value);
                return ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: isMarked ? Colors.orange.shade500 : Colors.white.withOpacity(0.1),
                    foregroundColor: Colors.white,
                    elevation: 0,
                    padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  icon: Icon(isMarked ? Icons.bookmark_added_rounded : Icons.bookmark_border_rounded, size: 18),
                  label: Text(isMarked ? "Remove Mark" : "Mark Review", style: const TextStyle(fontWeight: FontWeight.w600)),
                  onPressed: () {
                    controller.toggleMarkReview();
                    controller.saveProgress();
                  },
                );
              }),

              IconButton(
                style: IconButton.styleFrom(
                  backgroundColor: Colors.white.withOpacity(0.1),
                  padding: const EdgeInsets.all(12),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
                icon: const Icon(Icons.grid_view_rounded, color: Colors.white),
                onPressed: () {
                  Get.bottomSheet(
                    PaletteBottomSheet(),
                    backgroundColor: Colors.white,
                    isScrollControlled: true,
                  );
                },
              ),
            ],
          ),
        ),
      ),
    ),
    );
  }

  Widget _buildQuestionCard(Question q, int qIndex) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Elegant Question Container
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(20),
              boxShadow: [
                BoxShadow(color: Colors.black.withOpacity(0.04), blurRadius: 10, offset: const Offset(0, 4)),
              ],
              border: Border.all(color: Colors.grey.shade200),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                MathText(text: "Q${qIndex + 1}.  ${q.question}"),
                _buildImage(q.questionImage),
              ],
            ),
          ),
          
          const SizedBox(height: 24),
          
          // Options List
          ...q.options.asMap().entries.where((e) => e.value.toString().trim().isNotEmpty).map((entry) {
            int optIndex = entry.key;
            String optText = entry.value.toString();
            String? optImage = optIndex < q.optionImages.length ? q.optionImages[optIndex] : null;
            return Obx(() {
              final selectedAns = controller.answers[qIndex];
              final bool isSelected = selectedAns == optText;
              
              return GestureDetector(
                onTap: () {
                  controller.selectAnswer(optText);
                  controller.saveProgress();
                },
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  margin: const EdgeInsets.only(bottom: 12),
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
                  decoration: BoxDecoration(
                    color: isSelected ? Colors.blue.shade50 : Colors.white,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: isSelected ? Colors.blue.shade400 : Colors.grey.shade300,
                      width: isSelected ? 2 : 1,
                    ),
                    boxShadow: [
                      if (isSelected)
                        BoxShadow(color: Colors.blue.withOpacity(0.12), blurRadius: 8, offset: const Offset(0, 4))
                    ]
                  ),
                  child: Row(
                    children: [
                      AnimatedSwitcher(
                        duration: const Duration(milliseconds: 200),
                        child: Icon(
                          isSelected ? Icons.radio_button_checked_rounded : Icons.radio_button_off_rounded,
                          key: ValueKey<bool>(isSelected),
                          color: isSelected ? Colors.blue.shade600 : Colors.grey.shade400,
                          size: 24,
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            MathText(text: optText),
                            _buildImage(optImage),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              );
            });
          }),
        ],
      ),
    );
  }

  Widget _buildCategoryTab(String cat) {
    return Obx(() {
      final bool isAllTab = cat == "All";
      final bool isSelected = !isAllTab && controller.currentQuestionCategory == cat;
      final String label = isAllTab ? "All (${controller.questions.length})" : cat;
      return GestureDetector(
        key: isAllTab ? null : _keyForCategory(cat),
        onTap: () {
          controller.jumpToCategory(cat);
        },
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 220),
          margin: const EdgeInsets.symmetric(horizontal: 4),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          decoration: BoxDecoration(
            color: isSelected
                ? Colors.blue.shade600
                : (isAllTab ? Colors.blueGrey.shade50 : Colors.grey.shade200),
            borderRadius: BorderRadius.circular(20),
            border: isAllTab ? Border.all(color: Colors.blueGrey.shade200) : null,
            boxShadow: isSelected ? [BoxShadow(color: Colors.blue.withOpacity(0.3), blurRadius: 4)] : [],
          ),
          child: Center(
            child: Text(
              label,
              style: TextStyle(
                color: isSelected ? Colors.white : Colors.black87,
                fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
                fontSize: 13,
              ),
            ),
          ),
        ),
      );
    });
  }

  Widget _buildImage(String? imagePath) {
    if (imagePath == null || imagePath.trim().isEmpty) return const SizedBox.shrink();
    
    String fullUrl = imagePath;
    if (!fullUrl.startsWith('http')) {
      final domain = AppConfig.baseUrl.split('/api/').first;
      fullUrl = domain + (fullUrl.startsWith('/') ? fullUrl : '/$fullUrl');
    }

    return GestureDetector(
      onTap: () {
        Get.dialog(
          Dialog(
            backgroundColor: Colors.transparent,
            insetPadding: const EdgeInsets.all(10),
            child: Stack(
              clipBehavior: Clip.none,
              alignment: Alignment.center,
              children: [
                InteractiveViewer(
                  panEnabled: true,
                  minScale: 1.0,
                  maxScale: 4.0,
                  child: Image.network(fullUrl, fit: BoxFit.contain),
                ),
                Positioned(
                  top: -10,
                  right: -10,
                  child: IconButton(
                    icon: const Icon(Icons.close, color: Colors.white, size: 30),
                    onPressed: () => Get.back(),
                  ),
                ),
              ],
            ),
          ),
        );
      },
      child: Container(
        margin: const EdgeInsets.only(top: 12),
        constraints: const BoxConstraints(maxHeight: 200),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: Image.network(
            fullUrl, 
            fit: BoxFit.contain,
            errorBuilder: (context, error, stackTrace) => const SizedBox.shrink(),
          ),
        ),
      ),
    );
  }

  void _confirmExitBattle(BuildContext context) {
    Get.dialog(
      AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Row(
          children: [
            Icon(Icons.warning_amber_rounded, color: Colors.orange, size: 26),
            SizedBox(width: 8),
            Text("Exit Battle Exam?", style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
          ],
        ),
        content: const Text(
          "In Battle Exams, there is NO option to resume later.\n\nIf you exit now, your current answers will be submitted.",
          style: TextStyle(fontSize: 14, height: 1.4),
        ),
        actions: [
          TextButton(
            onPressed: () => Get.back(),
            child: const Text("Continue Exam", style: TextStyle(fontWeight: FontWeight.bold)),
          ),
          ElevatedButton(
            onPressed: () async {
              Get.back();
              await controller.submitResult();
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.redAccent,
              foregroundColor: Colors.white,
            ),
            child: const Text("Submit & Exit", style: TextStyle(fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
  }
}

