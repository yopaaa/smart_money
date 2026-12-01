import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ionicons/ionicons.dart';
import 'package:provider/provider.dart';
import 'package:smart_money/models/account_model.dart';
import 'package:smart_money/models/category_model.dart';
import 'package:smart_money/models/transaction_model.dart';
import 'package:smart_money/providers/theme_provider.dart';
import 'package:smart_money/providers/transaction_provider.dart';
import 'package:smart_money/constants/app_icons.dart';
import 'package:smart_money/screens/accounts/accounts_screen.dart';
import 'package:smart_money/screens/accounts/create_account_screen.dart';
import 'package:smart_money/screens/accounts/modify_account_order_screen.dart';
import 'package:smart_money/screens/home/history_screen.dart';
import 'package:smart_money/screens/home/main_navigation_screen.dart';
import 'package:smart_money/screens/home/search_screen.dart';
import 'package:smart_money/screens/settings/category_management_screen.dart';
import 'package:smart_money/screens/settings/file_export_screen.dart';
import 'package:smart_money/screens/settings/report_screen.dart';
import 'package:smart_money/screens/settings/settings_screen.dart';
import 'package:smart_money/screens/splash/splash_screen.dart';
import 'package:smart_money/screens/statistics/stats_screen.dart';
import 'package:smart_money/screens/transactions/transaction_detail_screen.dart';
import 'package:smart_money/screens/transactions/transaction_form_screen.dart';
import 'package:smart_money/widgets/animated_tab_bar.dart';
import 'package:smart_money/widgets/slide_indexed_stack.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('com.tekartik.sqflite'), (
          MethodCall methodCall,
        ) async {
          if (methodCall.method == 'getDatabasesPath') {
            return '/mock/databases';
          }
          if (methodCall.method == 'openDatabase') {
            return 1;
          }
          return <Map<String, dynamic>>[];
        });
  });

  testWidgets(
    'CreateAccountScreen renders all required fields matching design',
    (tester) async {
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider(create: (_) => ThemeProvider()),
            ChangeNotifierProvider(create: (_) => TransactionProvider()),
          ],
          child: const MaterialApp(home: CreateAccountScreen()),
        ),
      );

      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.text('Buat Akun'), findsOneWidget);
      expect(find.text('Nama Akun'), findsOneWidget);
      expect(find.text('Jumlah'), findsOneWidget);
      expect(find.text('Kategori'), findsOneWidget);
      expect(find.text('Pilih Ikon'), findsOneWidget);
      expect(find.text('Pilih Warna'), findsOneWidget);
      expect(find.text('Tampilkan Saldo Akun Ini ke Total'), findsOneWidget);
      expect(find.text('Deskripsi'), findsOneWidget);
      expect(find.text('TAMBAH TRANSAKSI'), findsOneWidget);

      // Tap icon picker container to verify modal dialog
      await tester.tap(find.byIcon(AppIcons.getIcon('cash')).first);
      await tester.pumpAndSettle();

      expect(find.text('Tutup'), findsOneWidget);
      await tester.tap(find.text('Tutup'));
      await tester.pumpAndSettle();
      expect(find.text('Tutup'), findsNothing);
    },
  );

  testWidgets('SettingsScreen renders sections matching design', (
    tester,
  ) async {
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider(create: (_) => ThemeProvider()),
          ChangeNotifierProvider(create: (_) => TransactionProvider()),
        ],
        child: const MaterialApp(home: SettingsScreen()),
      ),
    );

    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    expect(find.text('Settings'), findsOneWidget);
    expect(find.text('PROFILE'), findsOneWidget);
    expect(find.text('SECURITY'), findsOneWidget);
    expect(find.text('PREFERENCES'), findsOneWidget);
    expect(find.text('Account Information'), findsOneWidget);
    expect(find.text('Backup & Restore'), findsOneWidget);
    expect(find.text('Biometric Authentication'), findsOneWidget);
  });

  testWidgets('StatsScreen renders without overflow on 360px width screen', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider(create: (_) => ThemeProvider()),
          ChangeNotifierProvider(create: (_) => TransactionProvider()),
        ],
        child: const MaterialApp(home: StatsScreen()),
      ),
    );

    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    expect(find.text('Statistics'), findsOneWidget);
    expect(find.text('Expense'), findsOneWidget);
    expect(find.byIcon(Icons.calendar_month_outlined), findsOneWidget);
  });

  testWidgets('HistoryScreen renders AnimatedTabBar and PageView correctly', (
    tester,
  ) async {
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider(create: (_) => ThemeProvider()),
          ChangeNotifierProvider(create: (_) => TransactionProvider()),
        ],
        child: const MaterialApp(home: HistoryScreen()),
      ),
    );

    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    expect(find.byType(AnimatedTabBar), findsOneWidget);
    expect(find.byType(PageView), findsOneWidget);
    expect(find.byIcon(Ionicons.list), findsOneWidget);
    expect(find.byIcon(Ionicons.images), findsOneWidget);
  });

  testWidgets('SplashScreen renders logo and title', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: SplashScreen()));

    expect(find.text('Smart Money'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.byType(Image), findsOneWidget);
  });

  testWidgets('FileExportScreen renders CSV and Excel export options', (
    tester,
  ) async {
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider(create: (_) => ThemeProvider()),
          ChangeNotifierProvider(create: (_) => TransactionProvider()),
        ],
        child: const MaterialApp(home: FileExportScreen()),
      ),
    );

    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    expect(find.text('Export Data'), findsOneWidget);
    expect(find.text('Export CSV'), findsWidgets);
    expect(find.text('Export Excel (XLS)'), findsOneWidget);
    expect(find.text('Export Excel'), findsOneWidget);
  });

  testWidgets('ReportScreen renders fields and sends report dialog', (
    tester,
  ) async {
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider(create: (_) => ThemeProvider()),
          ChangeNotifierProvider(create: (_) => TransactionProvider()),
        ],
        child: const MaterialApp(home: ReportScreen()),
      ),
    );

    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    expect(find.text('Contact & Report'), findsOneWidget);
    expect(find.text('Judul / Subjek'), findsOneWidget);
    expect(find.text('Email Anda'), findsOneWidget);
    expect(find.text('Deskripsi Masalah / Masukan'), findsOneWidget);
    expect(find.text('KIRIM LAPORAN'), findsOneWidget);
  });

  testWidgets(
    'TransactionFormScreen renders vertical clean and compact fields',
    (tester) async {
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider(create: (_) => ThemeProvider()),
            ChangeNotifierProvider(create: (_) => TransactionProvider()),
          ],
          child: const MaterialApp(home: TransactionFormScreen()),
        ),
      );

      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      // Check title labels on top of input areas
      expect(find.text('Tanggal'), findsOneWidget);
      expect(find.text('Waktu'), findsOneWidget);
      expect(find.text('Judul Transaksi'), findsOneWidget);
      expect(find.textContaining('Jumlah'), findsOneWidget);
      expect(find.text('Kategori'), findsOneWidget);
      expect(find.text('Akun'), findsOneWidget);
      expect(find.text('Deskripsi & Foto (Opsional)'), findsOneWidget);
      expect(find.text('Tambah Transaksi'), findsOneWidget);

      // Switch tab to Transfer
      await tester.tap(find.text('Transfer'));
      await tester.pumpAndSettle();

      expect(find.text('Akun Sumber'), findsOneWidget);
      expect(find.text('Akun Tujuan'), findsOneWidget);
      expect(find.textContaining('Biaya Admin'), findsOneWidget);

      // Simulate keyboard opening and verify button stays above keyboard
      tester.view.viewInsets = const FakeViewPadding(bottom: 250);
      await tester.pump();
      expect(find.text('Tambah Transaksi'), findsOneWidget);
      final buttonRect = tester.getRect(find.text('Tambah Transaksi'));
      final screenHeight =
          tester.view.physicalSize.height / tester.view.devicePixelRatio;
      expect(buttonRect.bottom, lessThanOrEqualTo(screenHeight - 250));
    },
  );

  testWidgets(
    'TransactionDetailScreen renders form structure and action buttons matching old app',
    (tester) async {
      final sampleTx = TransactionModel(
        id: 'tx-123',
        title: 'Makan Siang',
        amount: 35000,
        type: 'expense',
        accountId: 'acc-1',
        createdAt: DateTime.now().millisecondsSinceEpoch.toString(),
      );

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider(create: (_) => ThemeProvider()),
            ChangeNotifierProvider(create: (_) => TransactionProvider()),
          ],
          child: MaterialApp(
            home: TransactionDetailScreen(
              transactionId: 'tx-123',
              initialTransaction: sampleTx,
            ),
          ),
        ),
      );

      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      // Header title
      expect(find.text('Expense Details'), findsOneWidget);

      // Form field labels
      expect(find.text('Tanggal'), findsOneWidget);
      expect(find.text('Waktu'), findsOneWidget);
      expect(find.text('Judul Transaksi'), findsOneWidget);
      expect(find.textContaining('Jumlah'), findsOneWidget);
      expect(find.text('Kategori'), findsOneWidget);
      expect(find.text('Akun'), findsOneWidget);
      expect(find.text('Deskripsi'), findsOneWidget);

      // Pre-filled value
      expect(find.text('Makan Siang'), findsOneWidget);

      // Slider tabs removed as requested
      expect(find.byType(AnimatedTabBar), findsNothing);

      // Bottom 3 action buttons matching old app
      expect(find.text('Hapus'), findsOneWidget);
      expect(find.text('Salin'), findsOneWidget);
      expect(find.text('Edit'), findsOneWidget);
    },
  );

  testWidgets(
    'TransactionFormScreen opens compact category & account modals matching design',
    (tester) async {
      final mockTx = _PickerMockTransactionProvider();

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider(create: (_) => ThemeProvider()),
            ChangeNotifierProvider<TransactionProvider>.value(value: mockTx),
          ],
          child: const MaterialApp(home: TransactionFormScreen()),
        ),
      );

      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      // Open Kategori modal
      await tester.tap(find.text('Makanan').first);
      await tester.pumpAndSettle();

      expect(find.byType(Dialog), findsOneWidget);
      expect(find.text('Minuman'), findsOneWidget);
      expect(find.text('Tutup'), findsOneWidget);

      await tester.tap(find.text('Minuman'));
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), findsNothing);
      expect(find.text('Minuman'), findsOneWidget);

      // Open Akun modal: compact single-line name only (no balance subtitle)
      await tester.tap(find.text('Cash On Hand').first);
      await tester.pumpAndSettle();

      expect(find.byType(Dialog), findsOneWidget);
      expect(find.text('Cash On Gopay'), findsOneWidget);
      expect(find.text('Tutup'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(Dialog),
          matching: find.textContaining('Rp'),
        ),
        findsNothing,
      );

      await tester.tap(find.text('Cash On Gopay'));
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), findsNothing);
      expect(find.text('Cash On Gopay'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'StatsScreen and SettingsScreen disable bottom SafeArea so body extends behind FAB notch',
    (tester) async {
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider(create: (_) => ThemeProvider()),
            ChangeNotifierProvider<TransactionProvider>.value(
              value: _PickerMockTransactionProvider(),
            ),
          ],
          child: const MaterialApp(home: StatsScreen()),
        ),
      );
      await tester.pumpAndSettle();

      final statsSafeArea = tester.widget<SafeArea>(find.byType(SafeArea).first);
      expect(statsSafeArea.bottom, isFalse);

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider(create: (_) => ThemeProvider()),
            ChangeNotifierProvider<TransactionProvider>.value(
              value: _PickerMockTransactionProvider(),
            ),
          ],
          child: const MaterialApp(home: SettingsScreen()),
        ),
      );
      await tester.pumpAndSettle();

      final settingsSafeArea = tester.widget<SafeArea>(
        find.byType(SafeArea).first,
      );
      expect(settingsSafeArea.bottom, isFalse);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'CategoryManagementScreen renders compact reorderable list and updates category order',
    (tester) async {
      final mockTx = _PickerMockTransactionProvider();

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider(create: (_) => ThemeProvider()),
            ChangeNotifierProvider<TransactionProvider>.value(value: mockTx),
          ],
          child: const MaterialApp(home: CategoryManagementScreen()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Categories'), findsOneWidget);
      expect(find.byType(ReorderableListView), findsOneWidget);
      expect(find.byIcon(Icons.drag_indicator_rounded), findsNWidgets(2));
      expect(
        tester.getTopLeft(find.text('Makanan')).dy,
        lessThan(tester.getTopLeft(find.text('Minuman')).dy),
      );

      // Persist reordered category order and verify order flips in provider & form
      await mockTx.updateCategoryOrder('expense', ['cat-2', 'cat-1']);
      await tester.pumpAndSettle();

      expect(
        tester.getTopLeft(find.text('Minuman')).dy,
        lessThan(tester.getTopLeft(find.text('Makanan')).dy),
      );
      expect(mockTx.getCategoriesByType('expense').first.name, 'Minuman');
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'ModifyAccountOrderScreen displays nested accounts inside each group for reordering',
    (tester) async {
      final mockTx = _PickerMockTransactionProvider();

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider(create: (_) => ThemeProvider()),
            ChangeNotifierProvider<TransactionProvider>.value(value: mockTx),
          ],
          child: const MaterialApp(home: ModifyAccountOrderScreen()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Modify Account Order'), findsOneWidget);
      expect(find.text('Cash'), findsOneWidget);
      expect(find.text('Cash On Hand'), findsOneWidget);
      expect(find.text('Cash On Gopay'), findsOneWidget);
      expect(find.text('E-Wallet'), findsOneWidget);
      expect(find.text('Shopee Pay'), findsOneWidget);
      // 2 group drag handles + 3 nested account drag handles = 5
      expect(find.byIcon(Icons.drag_indicator), findsNWidgets(5));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'SearchScreen autofocuses the search input immediately on open',
    (tester) async {
      final mockTx = _PickerMockTransactionProvider();

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider(create: (_) => ThemeProvider()),
            ChangeNotifierProvider<TransactionProvider>.value(value: mockTx),
          ],
          child: const MaterialApp(home: SearchScreen()),
        ),
      );
      await tester.pumpAndSettle();

      final textField = tester.widget<TextField>(find.byType(TextField));
      expect(textField.autofocus, isTrue);
      expect(textField.focusNode?.hasFocus, isTrue);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'SearchScreen limits initial list to last 10 days and searches older records when query entered',
    (tester) async {
      final mockTx = _PickerMockTransactionProvider();
      final oldDate = DateTime.now().subtract(const Duration(days: 20));
      mockTx.addMockTransactionDirect(
        TransactionModel(
          id: 'tx-old',
          title: 'Transaksi Lama',
          amount: 75000,
          type: 'expense',
          accountId: 'acc-1',
          createdAt: oldDate.millisecondsSinceEpoch.toString(),
          category: 'cat-1',
        ),
      );

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider(create: (_) => ThemeProvider()),
            ChangeNotifierProvider<TransactionProvider>.value(value: mockTx),
          ],
          child: const MaterialApp(home: SearchScreen()),
        ),
      );
      await tester.pumpAndSettle();

      // Default view shows recent (last 10 days) and excludes 20-day-old item
      expect(find.text('Beli Kopi'), findsOneWidget);
      expect(find.text('Transaksi Lama'), findsNothing);

      // Typing a keyword searches beyond the 10-day window (after debounce)
      await tester.enterText(find.byType(TextField), 'Lama');
      await tester.pump(const Duration(milliseconds: 260));
      await tester.pumpAndSettle();

      expect(find.text('Transaksi Lama'), findsOneWidget);
      expect(find.text('Beli Kopi'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Adding a copied transaction from Search returns directly to main HistoryScreen',
    (tester) async {
      tester.view.physicalSize = const Size(800, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final mockTx = _PickerMockTransactionProvider();

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider(create: (_) => ThemeProvider()),
            ChangeNotifierProvider<TransactionProvider>.value(value: mockTx),
          ],
          child: const MaterialApp(home: MainNavigationScreen()),
        ),
      );
      await tester.pumpAndSettle();

      // Switch to Accounts tab first to verify Copy returns to History tab (0)
      await tester.tap(find.byIcon(Ionicons.albums));
      await tester.pumpAndSettle();
      expect(tester.widget<SlideIndexedStack>(find.byType(SlideIndexedStack)).index, 2);

      // Push SearchScreen -> TransactionDetailScreen -> Salin -> TransactionFormScreen
      final navContext = tester.element(find.byType(MainNavigationScreen));
      Navigator.push(
        navContext,
        MaterialPageRoute(builder: (_) => const SearchScreen()),
      );
      await tester.pumpAndSettle();

      expect(find.byType(SearchScreen), findsOneWidget);
      await tester.tap(find.text('Beli Kopi'));
      await tester.pumpAndSettle();

      expect(find.byType(TransactionDetailScreen), findsOneWidget);
      await tester.tap(find.text('Salin'));
      await tester.pumpAndSettle();

      expect(find.byType(TransactionFormScreen), findsOneWidget);
      expect(find.text('Tambah Transaksi'), findsOneWidget);

      await tester.tap(find.text('Tambah Transaksi'));
      await tester.pumpAndSettle();

      // Must land directly on MainNavigationScreen tab 0 (History tab), skipping Detail & Search
      expect(find.byType(TransactionFormScreen), findsNothing);
      expect(find.byType(TransactionDetailScreen), findsNothing);
      expect(find.byType(SearchScreen), findsNothing);
      expect(find.byType(MainNavigationScreen), findsOneWidget);
      expect(tester.widget<SlideIndexedStack>(find.byType(SlideIndexedStack)).index, 0);
      expect(mockTx.addedCount, 1);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Horizontal swipe navigation flows smoothly across History -> Stats (Income/Expense) -> Accounts -> Settings and back',
    (tester) async {
      tester.view.physicalSize = const Size(800, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final mockTx = _PickerMockTransactionProvider();

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider(create: (_) => ThemeProvider()),
            ChangeNotifierProvider<TransactionProvider>.value(value: mockTx),
          ],
          child: const MaterialApp(home: MainNavigationScreen()),
        ),
      );
      await tester.pumpAndSettle();

      int currentTab() =>
          tester.widget<SlideIndexedStack>(find.byType(SlideIndexedStack)).index;

      Future<void> swipeLeftToRight(Finder target) async {
        await tester.fling(target, const Offset(300, 0), 1000);
        await tester.pumpAndSettle();
      }

      Future<void> swipeRightToLeft(Finder target) async {
        await tester.fling(target, const Offset(-300, 0), 1000);
        await tester.pumpAndSettle();
      }

      // 1. Start at History Transactions (index 0, sub-tab 0)
      expect(currentTab(), 0);
      expect(tester.widget<AnimatedTabBar>(find.byType(AnimatedTabBar)).activeIndex, 0);

      // Swipe to History Gallery (sub-tab 1)
      await swipeRightToLeft(find.byType(PageView));
      expect(currentTab(), 0);
      expect(tester.widget<AnimatedTabBar>(find.byType(AnimatedTabBar)).activeIndex, 1);

      // Swipe again past Gallery -> Statistics (Income)
      await swipeRightToLeft(find.byType(PageView));
      expect(currentTab(), 1);
      expect(find.text('Pemasukan'), findsOneWidget);

      // Swipe right on Stats -> Expense
      await swipeRightToLeft(find.byType(StatsScreen));
      expect(currentTab(), 1);
      expect(find.text('Pengeluaran'), findsOneWidget);

      // Swipe right again past Expense -> Accounts (Buckets)
      await swipeRightToLeft(find.byType(StatsScreen));
      expect(currentTab(), 2);

      // Swipe right on Accounts -> Settings
      await swipeRightToLeft(find.byType(AccountsScreen));
      expect(currentTab(), 3);

      // Swiping right on Settings stays at Settings (cannot go past end)
      await swipeRightToLeft(find.byType(SettingsScreen));
      expect(currentTab(), 3);

      // Now swipe backwards: Settings -> Accounts
      await swipeLeftToRight(find.byType(SettingsScreen));
      expect(currentTab(), 2);

      // Accounts -> Statistics (Expense)
      await swipeLeftToRight(find.byType(AccountsScreen));
      expect(currentTab(), 1);
      expect(find.text('Pengeluaran'), findsOneWidget);

      // Statistics Expense -> Income
      await swipeLeftToRight(find.byType(StatsScreen));
      expect(currentTab(), 1);
      expect(find.text('Pemasukan'), findsOneWidget);

      // Statistics Income -> History (Gallery)
      await swipeLeftToRight(find.byType(StatsScreen));
      expect(currentTab(), 0);
      expect(tester.widget<AnimatedTabBar>(find.byType(AnimatedTabBar)).activeIndex, 1);

      // History Gallery -> History Transactions
      await swipeLeftToRight(find.byType(PageView));
      expect(currentTab(), 0);
      expect(tester.widget<AnimatedTabBar>(find.byType(AnimatedTabBar)).activeIndex, 0);

      expect(tester.takeException(), isNull);
    },
  );
}

class _PickerMockTransactionProvider extends TransactionProvider {
  int addedCount = 0;

  late final List<TransactionModel> _mockTransactions = [
    TransactionModel(
      id: 'tx-1',
      title: 'Beli Kopi',
      amount: 25000,
      type: 'expense',
      accountId: 'acc-1',
      createdAt: DateTime.now().millisecondsSinceEpoch.toString(),
      category: 'cat-1',
    ),
  ];

  List<CategoryModel> _mockCats = [
    CategoryModel(
      id: 'cat-1',
      name: 'Makanan',
      icon: 'restaurant',
      color: '#E57373',
      type: 'expense',
    ),
    CategoryModel(
      id: 'cat-2',
      name: 'Minuman',
      icon: 'local_drink',
      color: '#42A5F5',
      type: 'expense',
    ),
  ];

  final List<AccountModel> _mockAccounts = [
    AccountModel(
      id: 'acc-1',
      name: 'Cash On Hand',
      balance: 250000,
      type: 'cash',
      icon: 'cash',
      iconColor: '#4CAF50',
    ),
    AccountModel(
      id: 'acc-2',
      name: 'Cash On Gopay',
      balance: 150000,
      type: 'cash',
      icon: 'cash',
      iconColor: '#66BB6A',
    ),
    AccountModel(
      id: 'acc-3',
      name: 'Shopee Pay',
      balance: 50000,
      type: 'ewallet',
      icon: 'wallet',
      iconColor: '#FFA726',
    ),
  ];

  @override
  Future<void> loadData() async {}

  @override
  List<AccountModel> get accounts => _mockAccounts;

  @override
  List<AccountGroup> get groupedAccounts => [
    AccountGroup(
      title: 'Cash',
      icon: 'cash',
      color: '#4CAF50',
      balance: 400000,
      accounts: _mockAccounts.where((a) => a.type == 'cash').toList(),
    ),
    AccountGroup(
      title: 'E-Wallet',
      icon: 'wallet',
      color: '#FFA726',
      balance: 50000,
      accounts: _mockAccounts.where((a) => a.type == 'ewallet').toList(),
    ),
  ];

  @override
  List<CategoryModel> getCategoriesByType(String type) =>
      _mockCats.where((c) => c.type == type).toList();

  @override
  AccountModel? findAccount(String? id) {
    if (id == null) return null;
    for (final a in _mockAccounts) {
      if (a.id == id) return a;
    }
    return null;
  }

  @override
  CategoryModel? getCategoryById(String? id) {
    if (id == null) return null;
    for (final c in _mockCats) {
      if (c.id == id) return c;
    }
    return null;
  }

  @override
  Future<TransactionModel?> getTransactionById(String id) async {
    for (final t in _mockTransactions) {
      if (t.id == id) return t;
    }
    return null;
  }

  @override
  Future<List<TransactionModel>> filterTransactions({
    String? type,
    String? category,
    String? accountId,
    int? startDate,
    int? endDate,
    int? minAmount,
    int? maxAmount,
    String? search,
    bool? hasImage,
    int? limit,
    int? offset,
  }) async {
    Iterable<TransactionModel> filtered = _mockTransactions.where((t) {
      if (type != null && t.type != type) return false;
      if (hasImage == true && (t.img == null || t.img!.isEmpty)) return false;
      final ts = t.dateTime.millisecondsSinceEpoch;
      if (startDate != null && ts < startDate) return false;
      if (endDate != null && ts > endDate) return false;
      if (search != null &&
          search.isNotEmpty &&
          !t.title.toLowerCase().contains(search.toLowerCase())) {
        return false;
      }
      return true;
    });
    if (limit != null) {
      filtered = filtered.take(limit);
    }
    return filtered.toList();
  }

  void addMockTransactionDirect(TransactionModel tx) {
    _mockTransactions.add(tx);
  }

  @override
  Future<void> addTransaction(TransactionModel tx) async {
    addedCount++;
    _mockTransactions.add(
      tx.copyWith(id: 'tx-added-$addedCount'),
    );
    notifyListeners();
  }

  @override
  Future<void> updateCategoryOrder(
    String type,
    List<String> orderedTypeIds,
  ) async {
    final map = {for (final c in _mockCats) c.id: c};
    _mockCats = [
      for (final id in orderedTypeIds)
        if (map[id] != null) map[id]!,
    ];
    notifyListeners();
  }
}
