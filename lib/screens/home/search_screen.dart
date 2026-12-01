import 'dart:async';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../models/transaction_model.dart';
import '../../providers/transaction_provider.dart';
import '../../utils/date_utils.dart';
import '../../widgets/transaction_item.dart';
import '../transactions/transaction_detail_screen.dart';

sealed class _SearchEntry {
  const _SearchEntry();
}

class _SearchHeaderEntry extends _SearchEntry {
  final GroupedTransaction group;
  const _SearchHeaderEntry(this.group);
}

class _SearchTxEntry extends _SearchEntry {
  final TransactionModel transaction;
  const _SearchTxEntry(this.transaction);
}

class _SearchSpacerEntry extends _SearchEntry {
  const _SearchSpacerEntry();
}

class SearchScreen extends StatefulWidget {
  const SearchScreen({super.key});

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  static const int _recentDaysLimit = 10;
  static const int _keywordSearchMaxResults = 100;

  final TextEditingController _searchController = TextEditingController();
  final FocusNode _searchFocusNode = FocusNode();
  Timer? _debounceTimer;

  String? _selectedType;
  String _lastQueryText = '';
  bool _hasSearchText = false;
  int _searchRequestId = 0;
  List<_SearchEntry> _entries = const [];

  @override
  void initState() {
    super.initState();
    _performSearch();
    _searchController.addListener(_onSearchTextChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _searchFocusNode.requestFocus();
      }
    });
  }

  void _onSearchTextChanged() {
    final currentText = _searchController.text;
    final hasText = currentText.isNotEmpty;
    if (hasText != _hasSearchText) {
      setState(() => _hasSearchText = hasText);
    }

    final trimmed = currentText.trim();
    if (trimmed == _lastQueryText) return;
    _lastQueryText = trimmed;

    _debounceTimer?.cancel();
    if (trimmed.isEmpty) {
      _performSearch();
    } else {
      _debounceTimer = Timer(
        const Duration(milliseconds: 220),
        _performSearch,
      );
    }
  }

  List<_SearchEntry> _buildFlattenedEntries(List<TransactionModel> txs) {
    if (txs.isEmpty) return const [];
    final grouped = AppDateUtils.groupTransactionsByDate(txs);
    final entries = <_SearchEntry>[];
    for (final group in grouped) {
      entries.add(_SearchHeaderEntry(group));
      for (final tx in group.transactions) {
        entries.add(_SearchTxEntry(tx));
      }
      entries.add(const _SearchSpacerEntry());
    }
    return entries;
  }

  Future<void> _performSearch() async {
    final requestId = ++_searchRequestId;
    final query = _searchController.text.trim();
    final provider = context.read<TransactionProvider>();

    int? startDateMs;
    int? limit;
    if (query.isEmpty) {
      final now = DateTime.now();
      final cutoff = DateTime(now.year, now.month, now.day)
          .subtract(const Duration(days: _recentDaysLimit - 1));
      startDateMs = cutoff.millisecondsSinceEpoch;
    } else {
      limit = _keywordSearchMaxResults;
    }

    final txs = await provider.filterTransactions(
      search: query.isEmpty ? null : query,
      type: _selectedType,
      startDate: startDateMs,
      limit: limit,
    );

    if (mounted && requestId == _searchRequestId) {
      final flattened = _buildFlattenedEntries(txs);
      setState(() {
        _entries = flattened;
      });
    }
  }

  @override
  void dispose() {
    _debounceTimer?.cancel();
    _searchController.removeListener(_onSearchTextChanged);
    _searchFocusNode.dispose();
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<TransactionProvider>();
    final currency = provider.currency;

    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'Search Transactions',
          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
        ),
      ),
      body: Column(
        children: [
          // Search input bar
          Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: 16.0,
              vertical: 8.0,
            ),
            child: TextField(
              controller: _searchController,
              focusNode: _searchFocusNode,
              autofocus: true,
              decoration: InputDecoration(
                hintText: 'Search by title or description...',
                hintStyle: TextStyle(color: Colors.grey.shade400, fontSize: 14),
                prefixIcon: const Icon(Icons.search, color: Colors.grey),
                suffixIcon: _hasSearchText
                    ? IconButton(
                        icon: const Icon(Icons.clear, color: Colors.grey),
                        onPressed: () => _searchController.clear(),
                      )
                    : null,
                filled: true,
                fillColor: Colors.grey.shade100,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 12,
                ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(24),
                  borderSide: BorderSide(color: Colors.grey.shade300),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(24),
                  borderSide: BorderSide(color: Colors.grey.shade300),
                ),
              ),
            ),
          ),

          // 3 Filter Pills: Income | Expense | Transfer (Screenshot 8)
          Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: 16.0,
              vertical: 6.0,
            ),
            child: Row(
              children: [
                _buildFilterPill('income', 'Income'),
                const SizedBox(width: 8),
                _buildFilterPill('expense', 'Expense'),
                const SizedBox(width: 8),
                _buildFilterPill('transfer', 'Transfer'),
              ],
            ),
          ),
          const SizedBox(height: 8),

          // Grouped Results List (flattened for lazy rendering)
          Expanded(
            child: _entries.isEmpty
                ? const Center(
                    child: Text(
                      'No matching transactions found',
                      style: TextStyle(color: Colors.grey),
                    ),
                  )
                : ListView.builder(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 8,
                    ),
                    itemCount: _entries.length,
                    itemBuilder: (context, index) {
                      final entry = _entries[index];
                      switch (entry) {
                        case _SearchHeaderEntry(:final group):
                          return TransactionDateHeader(
                            group: group,
                            currency: currency,
                          );
                        case _SearchTxEntry(:final transaction):
                          return TransactionItemTile(
                            item: transaction,
                            category:
                                provider.getCategoryById(transaction.category),
                            currency: currency,
                            onTap: () {
                              Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (_) => TransactionDetailScreen(
                                    transactionId: transaction.id,
                                  ),
                                ),
                              ).then((_) => _performSearch());
                            },
                          );
                        case _SearchSpacerEntry():
                          return const SizedBox(height: 15);
                      }
                    },
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildFilterPill(String type, String label) {
    final isSelected = _selectedType == type;

    return Expanded(
      child: GestureDetector(
        onTap: () {
          setState(() {
            _selectedType = isSelected ? null : type;
          });
          _debounceTimer?.cancel();
          _performSearch();
        },
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 8),
          decoration: BoxDecoration(
            color: isSelected ? Colors.grey.shade200 : Colors.grey.shade100,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: isSelected ? Colors.black87 : Colors.grey.shade300,
              width: isSelected ? 1.5 : 1.0,
            ),
          ),
          child: Center(
            child: Text(
              label,
              style: TextStyle(
                fontSize: 13,
                fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
                color: isSelected ? Colors.black87 : Colors.grey.shade700,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
