import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gap/gap.dart';
import 'package:social_stream_next/src/core/theme/app_colors.dart';
import 'package:social_stream_next/src/core/utils/timezone_helper.dart';
import 'package:social_stream_next/src/data/services/social_api_service.dart';

class CalendarScreen extends ConsumerStatefulWidget {
  const CalendarScreen({super.key});

  @override
  ConsumerState<CalendarScreen> createState() => _CalendarScreenState();
}

class _CalendarScreenState extends ConsumerState<CalendarScreen> {
  DateTime _selectedDate = TimezoneHelper.now();
  DateTime _focusedMonth = TimezoneHelper.now();
  String _selectedPlatformFilter = 'All';
  String _selectedStatusFilter = 'All';
  bool _isLoading = false;
  List<Map<String, dynamic>> _allPosts = []; // Cache all posts for filtering
  final SocialApiService _apiService = SocialApiService();

  @override
  void initState() {
    super.initState();
    _loadAllPosts();
  }

  /// Load all posts (scheduled and published) for filtering across all months
  Future<void> _loadAllPosts() async {
    setState(() => _isLoading = true);
    
    try {
      print('📅 Calendar: Loading all posts for filtering');
      
      List<Map<String, dynamic>> posts = [];
      
      // Try to get all posts first
      try {
        posts = await _apiService.getAllPosts();
        print('📅 Calendar: Received ${posts.length} total posts');
      } catch (e) {
        print('⚠️ All posts API failed, trying scheduled posts API: $e');
        // Fallback to scheduled posts
        try {
          posts = await _apiService.getScheduledPosts();
          print('📅 Calendar: Received ${posts.length} scheduled posts');
        } catch (e2) {
          print('⚠️ Scheduled posts API failed, trying date range: $e2');
          // Final fallback - load a wide date range (1 year back, 1 year forward)
          final now = TimezoneHelper.now();
          final firstDay = DateTime(now.year - 1, now.month, 1);
          final lastDay = DateTime(now.year + 1, now.month + 1, 0, 23, 59, 59);
          posts = await _apiService.getPostsByDateRange(
            startDate: firstDay,
            endDate: lastDay,
          );
          print('📅 Calendar: Received ${posts.length} posts from date range API');
        }
      }
      
      if (posts.isNotEmpty) {
        print('📅 Calendar: First post data: ${posts.first}');
      }
      
      if (mounted) {
        setState(() {
          _allPosts = posts;
          _isLoading = false;
        });
      }
    } catch (e) {
      print('❌ Error loading posts: $e');
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  /// Get filtered posts based on platform and status filters
  List<Map<String, dynamic>> _getFilteredPosts() {
    return _allPosts.where((post) {
      // Apply platform filter
      if (_selectedPlatformFilter != 'All') {
        final platforms = (post['platforms'] as List?)
            ?.map((p) => p.toString().toLowerCase())
            .toList() ??
            [post['platform']?.toString().toLowerCase() ?? 'unknown'];
        if (!platforms.contains(_selectedPlatformFilter.toLowerCase())) {
          return false;
        }
      }
      
      // Apply status filter
      if (_selectedStatusFilter != 'All') {
        // Determine the actual status of the post
        String postStatus = post['status']?.toString().toLowerCase() ?? '';
        
        // If status is explicitly 'scheduled' in DB, it's a scheduled post
        // If status is 'posted' or 'published' in DB, it's a posted post
        // Otherwise, determine based on dates
        final now = TimezoneHelper.now();
        bool isScheduled = false;
        bool isPosted = false;
        
        if (postStatus == 'scheduled') {
          isScheduled = true;
        } else if (postStatus == 'posted' || postStatus == 'published') {
          isPosted = true;
        } else {
          // Determine based on scheduledDate
          if (post['scheduledDate'] != null) {
            try {
              final scheduledDate = TimezoneHelper.parseFromServer(post['scheduledDate'].toString());
              if (scheduledDate.isAfter(now)) {
                isScheduled = true;
              } else {
                isPosted = true;
              }
            } catch (e) {
              // Default to scheduled if can't parse
              isScheduled = true;
            }
          } else if (post['publishedAt'] != null) {
            isPosted = true;
          } else {
            // No date info, default to scheduled
            isScheduled = true;
          }
        }
        
        // Check if the post matches the selected filter
        if (_selectedStatusFilter == 'Scheduled' && !isScheduled) {
          return false;
        }
        if (_selectedStatusFilter == 'Posted' && !isPosted) {
          return false;
        }
      }
      
      return true;
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.grey[50],
      body: SafeArea(
        child: Column(
          children: [
            // App Bar
            Container(
              decoration: BoxDecoration(
                color: Colors.white,
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withOpacity(0.05),
                    blurRadius: 10,
                    offset: const Offset(0, 2),
                  ),
                ],
              ),
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
              child: Column(
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'Calendar',
                        style: TextStyle(
                          fontSize: 28,
                          fontWeight: FontWeight.bold,
                          color: Colors.black87,
                          letterSpacing: -0.5,
                        ),
                      ),
                      Row(
                        children: [
                          Container(
                            decoration: BoxDecoration(
                              color: _hasActiveFilters() 
                                ? AppColors.brandBlue.withOpacity(0.1)
                                : Colors.grey[100],
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: TextButton.icon(
                              icon: Icon(
                                Icons.filter_list_rounded,
                                color: _hasActiveFilters() 
                                  ? AppColors.brandBlue 
                                  : Colors.black87,
                                size: 20,
                              ),
                              label: Text(
                                'Filter',
                                style: TextStyle(
                                  color: _hasActiveFilters() 
                                    ? AppColors.brandBlue 
                                    : Colors.black87,
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              onPressed: _showFilterDialog,
                              style: TextButton.styleFrom(
                                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                minimumSize: Size.zero,
                                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              ),
                            ),
                          ),
                          const Gap(8),
                          Container(
                            decoration: BoxDecoration(
                              color: Colors.grey[100],
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: TextButton.icon(
                              icon: const Icon(
                                Icons.today_rounded,
                                color: Colors.black87,
                                size: 20,
                              ),
                              label: const Text(
                                'Today',
                                style: TextStyle(
                                  color: Colors.black87,
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              onPressed: () {
                                setState(() {
                                  _selectedDate = TimezoneHelper.now();
                                  _focusedMonth = TimezoneHelper.now();
                                });
                              },
                              style: TextButton.styleFrom(
                                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                minimumSize: Size.zero,
                                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                  // Filter Chips
                  if (_hasActiveFilters())
                    Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          if (_selectedPlatformFilter != 'All')
                            _buildFilterChip(_selectedPlatformFilter, () {
                              setState(() {
                                _selectedPlatformFilter = 'All';
                              });
                            }),
                          if (_selectedStatusFilter != 'All')
                            _buildFilterChip(_selectedStatusFilter, () {
                              setState(() {
                                _selectedStatusFilter = 'All';
                              });
                            }),
                          // Show filtered post count
                          _buildFilterChip(
                            '${_getFilteredPosts().length} posts',
                            () {},
                            isRemovable: false,
                            icon: Icons.article_outlined,
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),

            // Calendar View
            // Month Navigator
            Container(
              margin: const EdgeInsets.symmetric(horizontal: 8),
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withOpacity(0.04),
                    blurRadius: 8,
                    offset: const Offset(0, 2),
                  ),
                ],
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Container(
                    decoration: BoxDecoration(
                      color: Colors.grey[100],
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: IconButton(
                      icon: const Icon(Icons.chevron_left_rounded, size: 24),
                      onPressed: () {
                        setState(() {
                          _focusedMonth = DateTime(
                            _focusedMonth.year,
                            _focusedMonth.month - 1,
                          );
                        });
                      },
                    ),
                  ),
                  Text(
                    '${_getMonthName(_focusedMonth.month)} ${_focusedMonth.year}',
                    style: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.bold,
                      color: Colors.black87,
                      letterSpacing: -0.3,
                    ),
                  ),
                  Container(
                    decoration: BoxDecoration(
                      color: Colors.grey[100],
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: IconButton(
                      icon: const Icon(Icons.chevron_right_rounded, size: 24),
                      onPressed: () {
                        setState(() {
                          _focusedMonth = DateTime(
                            _focusedMonth.year,
                            _focusedMonth.month + 1,
                          );
                        });
                      },
                    ),
                  ),
                ],
              ),
            ),

            const Gap(16),

            // Calendar Grid
            _isLoading 
                ? Container(
                    margin: const EdgeInsets.symmetric(horizontal: 8),
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: const Center(
                      child: Padding(
                        padding: EdgeInsets.all(32.0),
                        child: CircularProgressIndicator(),
                      ),
                    ),
                  )
                : Container(
                    margin: const EdgeInsets.symmetric(horizontal: 8),
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(16),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withOpacity(0.04),
                          blurRadius: 8,
                          offset: const Offset(0, 2),
                        ),
                      ],
                    ),
                    child: _buildCalendarGrid(),
                  ),

            const Gap(20),

            // Selected Date Posts
            Expanded(
              child: SingleChildScrollView(
                child: _buildSelectedDatePosts(),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCalendarGrid() {
    final firstDayOfMonth = DateTime(_focusedMonth.year, _focusedMonth.month, 1);
    final lastDayOfMonth = DateTime(_focusedMonth.year, _focusedMonth.month + 1, 0);
    final daysInMonth = lastDayOfMonth.day;
    final startWeekday = firstDayOfMonth.weekday % 7;

    return Column(
      children: [
        // Week days header
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceAround,
          children: ['S', 'M', 'T', 'W', 'T', 'F', 'S']
              .map((day) => SizedBox(
                    width: 44,
                    child: Center(
                      child: Text(
                        day,
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 14,
                          color: Colors.grey[700],
                          letterSpacing: 0.5,
                        ),
                      ),
                    ),
                  ))
              .toList(),
        ),
        const Gap(10),
        // Calendar days
        ...List.generate(
          ((daysInMonth + startWeekday) / 7).ceil(),
          (weekIndex) {
            return Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceAround,
                children: List.generate(7, (dayIndex) {
                  final dayNumber = weekIndex * 7 + dayIndex - startWeekday + 1;
                  if (dayNumber < 1 || dayNumber > daysInMonth) {
                    return const SizedBox(width: 44, height: 44);
                  }

                  final date = DateTime(_focusedMonth.year, _focusedMonth.month, dayNumber);
                  final isSelected = _isSameDay(date, _selectedDate);
                  final isToday = _isSameDay(date, TimezoneHelper.now());
                  final postCount = _getPostCountForDate(date);

                  return GestureDetector(
                    onTap: () {
                      setState(() {
                        _selectedDate = date;
                      });
                    },
                    child: Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        gradient: isSelected
                            ? LinearGradient(
                                colors: [
                                  AppColors.brandBlue,
                                  AppColors.brandBlue.withOpacity(0.8),
                                ],
                                begin: Alignment.topLeft,
                                end: Alignment.bottomRight,
                              )
                            : null,
                        color: isSelected
                            ? null
                            : isToday
                                ? AppColors.brandBlue.withOpacity(0.08)
                                : Colors.transparent,
                        borderRadius: BorderRadius.circular(12),
                        border: isToday && !isSelected
                            ? Border.all(color: AppColors.brandBlue, width: 2)
                            : null,
                        boxShadow: isSelected
                            ? [
                                BoxShadow(
                                  color: AppColors.brandBlue.withOpacity(0.3),
                                  blurRadius: 8,
                                  offset: const Offset(0, 2),
                                ),
                              ]
                            : null,
                      ),
                      child: Stack(
                        children: [
                          Center(
                            child: Text(
                              '$dayNumber',
                              style: TextStyle(
                                fontWeight: isSelected ? FontWeight.w700 : FontWeight.w600,
                                fontSize: 15,
                                color: isSelected ? Colors.white : Colors.black87,
                              ),
                            ),
                          ),
                          if (postCount > 0)
                            Positioned(
                              right: 2,
                              top: 2,
                              child: Container(
                                padding: const EdgeInsets.all(4),
                                decoration: BoxDecoration(
                                  color: isSelected ? Colors.white : AppColors.brandBlue,
                                  shape: BoxShape.circle,
                                  boxShadow: [
                                    BoxShadow(
                                      color: Colors.black.withOpacity(0.1),
                                      blurRadius: 4,
                                      offset: const Offset(0, 1),
                                    ),
                                  ],
                                ),
                                constraints: const BoxConstraints(
                                  minWidth: 18,
                                  minHeight: 18,
                                ),
                                child: Center(
                                  child: Text(
                                    '$postCount',
                                    style: TextStyle(
                                      color: isSelected ? AppColors.brandBlue : Colors.white,
                                      fontSize: 10,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  );
                }),
              ),
            );
          },
        ),
      ],
    );
  }

  Widget _buildSelectedDatePosts() {
    final posts = _getPostsForDate(_selectedDate);
    final isToday = _isSameDay(_selectedDate, TimezoneHelper.now());

    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16),
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.04),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      isToday ? 'Today\'s Posts' : 'Posts on ${_selectedDate.day} ${_getMonthName(_selectedDate.month)}',
                      style: const TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                        color: Colors.black87,
                        letterSpacing: -0.3,
                      ),
                    ),
                    const Gap(4),
                    Text(
                      '${posts.length} ${posts.length == 1 ? 'post' : 'posts'} scheduled',
                      style: TextStyle(
                        fontSize: 13,
                        color: Colors.grey[600],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const Gap(20),
          if (posts.isEmpty)
            Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 40),
                child: Column(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(20),
                      decoration: BoxDecoration(
                        color: Colors.grey[100],
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        Icons.event_busy_rounded,
                        size: 48,
                        color: Colors.grey[400],
                      ),
                    ),
                    const Gap(16),
                    Text(
                      'No posts scheduled',
                      style: TextStyle(
                        color: Colors.grey[700],
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const Gap(4),
                    Text(
                      'Create a post for this day',
                      style: TextStyle(
                        color: Colors.grey[500],
                        fontSize: 13,
                      ),
                    ),
                  ],
                ),
              ),
            )
          else
            ...posts.map((post) => Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: _PostItem(post: post, showDate: _hasActiveFilters()),
                )),
        ],
      ),
    );
  }

  bool _isSameDay(DateTime date1, DateTime date2) {
    return date1.year == date2.year &&
        date1.month == date2.month &&
        date1.day == date2.day;
  }

  String _getMonthName(int month) {
    const months = [
      'January',
      'February',
      'March',
      'April',
      'May',
      'June',
      'July',
      'August',
      'September',
      'October',
      'November',
      'December'
    ];
    return months[month - 1];
  }

  bool _hasActiveFilters() {
    return _selectedPlatformFilter != 'All' || _selectedStatusFilter != 'All';
  }

  Widget _buildFilterChip(String label, VoidCallback onRemove, {bool isRemovable = true, IconData? icon}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: AppColors.brandBlue.withOpacity(0.15),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: AppColors.brandBlue.withOpacity(0.3),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 14, color: AppColors.brandBlue),
            const Gap(4),
          ],
          Text(
            label,
            style: TextStyle(
              color: AppColors.brandBlue,
              fontWeight: FontWeight.w600,
              fontSize: 13,
            ),
          ),
          if (isRemovable) ...[
            const Gap(6),
            GestureDetector(
              onTap: onRemove,
              child: Icon(
                Icons.close_rounded,
                size: 16,
                color: AppColors.brandBlue,
              ),
            ),
          ],
        ],
      ),
    );
  }

  int _getPostCountForDate(DateTime date) {
    final filteredPosts = _getFilteredPosts();
    final matchingPosts = filteredPosts.where((post) {
      // Check for scheduledDate first (for scheduled posts)
      final scheduledDateStr = post['scheduledDate']?.toString();
      if (scheduledDateStr != null && scheduledDateStr.isNotEmpty) {
        final scheduledDate = TimezoneHelper.parseFromServer(scheduledDateStr);
        return scheduledDate.year == date.year &&
            scheduledDate.month == date.month &&
            scheduledDate.day == date.day;
      }
      
      // Check for publishedAt (for published posts)
      final publishedAtStr = post['publishedAt']?.toString();
      if (publishedAtStr != null && publishedAtStr.isNotEmpty) {
        final publishedAt = TimezoneHelper.parseFromServer(publishedAtStr);
        return publishedAt.year == date.year &&
            publishedAt.month == date.month &&
            publishedAt.day == date.day;
      }
      
      // Check for createdAt (as fallback)
      final createdAtStr = post['createdAt']?.toString();
      if (createdAtStr != null && createdAtStr.isNotEmpty) {
        final createdAt = TimezoneHelper.parseFromServer(createdAtStr);
        return createdAt.year == date.year &&
            createdAt.month == date.month &&
            createdAt.day == date.day;
      }
      
      return false;
    }).toList();
    
    return matchingPosts.length;
  }

  List<Map<String, dynamic>> _getPostsForDate(DateTime date) {
    final filteredPosts = _getFilteredPosts();
    return filteredPosts.where((post) {
      // Check for scheduledDate first (for scheduled posts)
      final scheduledDateStr = post['scheduledDate']?.toString();
      if (scheduledDateStr != null && scheduledDateStr.isNotEmpty) {
        final scheduledDate = TimezoneHelper.parseFromServer(scheduledDateStr);
        return scheduledDate.year == date.year &&
            scheduledDate.month == date.month &&
            scheduledDate.day == date.day;
      }
      
      // Check for publishedAt (for published posts)
      final publishedAtStr = post['publishedAt']?.toString();
      if (publishedAtStr != null && publishedAtStr.isNotEmpty) {
        final publishedAt = TimezoneHelper.parseFromServer(publishedAtStr);
        return publishedAt.year == date.year &&
            publishedAt.month == date.month &&
            publishedAt.day == date.day;
      }
      
      // Check for createdAt (as fallback)
      final createdAtStr = post['createdAt']?.toString();
      if (createdAtStr != null && createdAtStr.isNotEmpty) {
        final createdAt = TimezoneHelper.parseFromServer(createdAtStr);
        return createdAt.year == date.year &&
            createdAt.month == date.month &&
            createdAt.day == date.day;
      }
      
      return false;
    }).map((post) {
      // Determine which date field to use for time display
      DateTime? postDate;
      final scheduledDateStr = post['scheduledDate']?.toString();
      final publishedAtStr = post['publishedAt']?.toString();
      final createdAtStr = post['createdAt']?.toString();
      
      if (scheduledDateStr != null && scheduledDateStr.isNotEmpty) {
        postDate = TimezoneHelper.parseFromServer(scheduledDateStr);
      } else if (publishedAtStr != null && publishedAtStr.isNotEmpty) {
        postDate = TimezoneHelper.parseFromServer(publishedAtStr);
      } else if (createdAtStr != null && createdAtStr.isNotEmpty) {
        postDate = TimezoneHelper.parseFromServer(createdAtStr);
      }
      
      if (postDate == null) {
        postDate = TimezoneHelper.now();
      }
      
      final hour = postDate.hour > 12 ? postDate.hour - 12 : postDate.hour;
      final minute = postDate.minute.toString().padLeft(2, '0');
      final period = postDate.hour >= 12 ? 'PM' : 'AM';
      
      final platforms = (post['platforms'] as List?)?.map((p) => p.toString()).toList() ?? 
          [post['platform']?.toString() ?? 'Unknown'];
      
      // Capitalize platform names
      final formattedPlatforms = platforms.map((p) => 
        p.substring(0, 1).toUpperCase() + p.substring(1).toLowerCase()
      ).toList();
      
      final content = post['content']?.toString() ?? post['caption']?.toString() ?? 'Untitled Post';
      final truncatedContent = content.length > 50 ? '${content.substring(0, 50)}...' : content;
      
      // Determine status based on actual dates
      String status = post['status']?.toString() ?? 'scheduled';
      
      // Preserve draft status explicitly, otherwise determine from dates
      if (status != 'draft') {
        final now = TimezoneHelper.now();
        
        // Use the postDate we already calculated to determine status
        if (postDate.isBefore(now)) {
          status = 'posted';
        } else {
          status = 'scheduled';
        }
      }
      
      // Get media URL from either mediaUrls array or mediaUrl field
      final mediaUrls = post['mediaUrls'] as List?;
      final mediaUrl = mediaUrls != null && mediaUrls.isNotEmpty
          ? mediaUrls[0].toString()
          : post['mediaUrl']?.toString();
      
      // Format the full date
      final now = TimezoneHelper.now();
      final today = DateTime(now.year, now.month, now.day);
      final postDay = DateTime(postDate.year, postDate.month, postDate.day);
      String dateDisplay;
      if (postDay == today) {
        dateDisplay = 'Today';
      } else if (postDay == today.subtract(const Duration(days: 1))) {
        dateDisplay = 'Yesterday';
      } else if (postDay.isAfter(today.subtract(const Duration(days: 7)))) {
        // Within last week, show day name
        final days = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];
        dateDisplay = days[postDate.weekday - 1];
      } else {
        dateDisplay = '${postDate.day} ${_getMonthName(postDate.month)} ${postDate.year}';
      }
      
      return {
        'title': truncatedContent,
        'time': '$hour:$minute $period',
        'date': dateDisplay,
        'fullDate': postDate,
        'platforms': formattedPlatforms,
        'status': status.substring(0, 1).toUpperCase() + status.substring(1),
        'mediaUrl': mediaUrl,
      };
    }).toList();
  }

  void _showFilterDialog() {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
        ),
        title: const Text(
          'Filter Posts',
          style: TextStyle(
            fontSize: 22,
            fontWeight: FontWeight.bold,
            letterSpacing: -0.3,
          ),
        ),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(bottom: 12, left: 4),
                child: Text(
                  'Platforms',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: Colors.grey[700],
                  ),
                ),
              ),
              _PlatformFilterOption('All', _selectedPlatformFilter == 'All', Icons.apps_rounded),
              _PlatformFilterOption('Facebook', _selectedPlatformFilter == 'Facebook', Icons.facebook),
              _PlatformFilterOption('Instagram', _selectedPlatformFilter == 'Instagram', Icons.photo_camera_rounded),
              _PlatformFilterOption('Pinterest', _selectedPlatformFilter == 'Pinterest', Icons.push_pin),
              const Gap(16),
              Divider(color: Colors.grey[300], thickness: 1),
              const Gap(16),
              Padding(
                padding: const EdgeInsets.only(bottom: 12, left: 4),
                child: Text(
                  'Status',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: Colors.grey[700],
                  ),
                ),
              ),
              _StatusFilterOption('All', _selectedStatusFilter == 'All', Icons.select_all),
              _StatusFilterOption('Scheduled', _selectedStatusFilter == 'Scheduled', Icons.schedule_rounded),
              _StatusFilterOption('Posted', _selectedStatusFilter == 'Posted', Icons.check_circle_rounded),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(
              'Close',
              style: TextStyle(
                color: AppColors.brandBlue,
                fontWeight: FontWeight.w600,
                fontSize: 15,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _PlatformFilterOption(String label, bool isSelected, IconData icon) {
    return InkWell(
      onTap: () {
        setState(() {
          _selectedPlatformFilter = label;
        });
        Navigator.pop(context);
      },
      borderRadius: BorderRadius.circular(12),
      child: Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        decoration: BoxDecoration(
          color: isSelected ? AppColors.brandBlue.withOpacity(0.1) : Colors.transparent,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: isSelected ? AppColors.brandBlue.withOpacity(0.3) : Colors.transparent,
            width: 1.5,
          ),
        ),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: isSelected 
                  ? AppColors.brandBlue.withOpacity(0.15) 
                  : Colors.grey[100],
                borderRadius: BorderRadius.circular(8),
              ),
              child: Icon(
                icon,
                size: 20,
                color: isSelected ? AppColors.brandBlue : Colors.grey[600],
              ),
            ),
            const Gap(12),
            Expanded(
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
                  color: isSelected ? AppColors.brandBlue : Colors.black87,
                ),
              ),
            ),
            if (isSelected)
              Icon(
                Icons.check_circle_rounded,
                color: AppColors.brandBlue,
                size: 22,
              ),
          ],
        ),
      ),
    );
  }

  Widget _StatusFilterOption(String label, bool isSelected, IconData icon) {
    return InkWell(
      onTap: () {
        setState(() {
          _selectedStatusFilter = label;
        });
        Navigator.pop(context);
      },
      borderRadius: BorderRadius.circular(12),
      child: Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        decoration: BoxDecoration(
          color: isSelected ? AppColors.brandBlue.withOpacity(0.1) : Colors.transparent,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: isSelected ? AppColors.brandBlue.withOpacity(0.3) : Colors.transparent,
            width: 1.5,
          ),
        ),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: isSelected 
                  ? AppColors.brandBlue.withOpacity(0.15) 
                  : Colors.grey[100],
                borderRadius: BorderRadius.circular(8),
              ),
              child: Icon(
                icon,
                size: 20,
                color: isSelected ? AppColors.brandBlue : Colors.grey[600],
              ),
            ),
            const Gap(12),
            Expanded(
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
                  color: isSelected ? AppColors.brandBlue : Colors.black87,
                ),
              ),
            ),
            if (isSelected)
              Icon(
                Icons.check_circle_rounded,
                color: AppColors.brandBlue,
                size: 22,
              ),
          ],
        ),
      ),
    );
  }
}

class _PostItem extends StatelessWidget {
  final Map<String, dynamic> post;
  final bool showDate;

  const _PostItem({required this.post, this.showDate = false});

  bool get _isVideo {
    final mediaUrl = post['mediaUrl'] as String?;
    if (mediaUrl == null) return false;
    final url = mediaUrl.toLowerCase();
    return url.endsWith('.mp4') || url.endsWith('.mov') || url.endsWith('.avi') || url.endsWith('.mkv');
  }

  @override
  Widget build(BuildContext context) {
    final mediaUrl = post['mediaUrl'] as String?;
    final hasMedia = mediaUrl != null && mediaUrl.isNotEmpty;
    
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.grey[200]!, width: 1.5),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.02),
            blurRadius: 4,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Row(
        children: [
          Container(
            width: 56,
            height: 56,
            decoration: BoxDecoration(
              gradient: hasMedia ? null : LinearGradient(
                colors: [
                  AppColors.brandBlue,
                  const Color(0xFFB429F9),
                ],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              color: hasMedia ? Colors.grey[200] : null,
              borderRadius: BorderRadius.circular(12),
              boxShadow: [
                BoxShadow(
                  color: AppColors.brandBlue.withOpacity(0.3),
                  blurRadius: 8,
                  offset: const Offset(0, 2),
                ),
              ],
            ),
            clipBehavior: Clip.hardEdge,
            child: hasMedia
                ? Stack(
                    fit: StackFit.expand,
                    children: [
                      Image.network(
                        mediaUrl!,
                        fit: BoxFit.cover,
                        errorBuilder: (context, error, stackTrace) {
                          return Container(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                colors: [
                                  AppColors.brandBlue.withOpacity(0.3),
                                  const Color(0xFFB429F9).withOpacity(0.3),
                                ],
                              ),
                            ),
                            child: const Icon(Icons.image, color: Colors.white, size: 28),
                          );
                        },
                      ),
                      if (_isVideo)
                        Container(
                          color: Colors.black.withOpacity(0.3),
                          child: const Center(
                            child: Icon(
                              Icons.play_circle_outline,
                              color: Colors.white,
                              size: 24,
                            ),
                          ),
                        ),
                    ],
                  )
                : const Icon(
                    Icons.photo_library_rounded,
                    color: Colors.white,
                    size: 26,
                  ),
          ),
          const Gap(14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  post['title'],
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: Colors.black87,
                    height: 1.3,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const Gap(6),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: (post['platforms'] as List<String>)
                      .map((platform) => _PlatformBadge(platform: platform))
                      .toList(),
                ),
                const Gap(6),
                Row(
                  children: [
                    Icon(Icons.calendar_today_rounded, size: 13, color: Colors.grey[500]),
                    const Gap(4),
                    Text(
                      showDate ? '${post['date']} • ${post['time']}' : post['time'],
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w500,
                        color: Colors.grey[600],
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const Gap(12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: AppColors.brandBlue.withOpacity(0.12),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text(
              post['status'],
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: AppColors.brandBlue,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _PlatformBadge extends StatelessWidget {
  final String platform;

  const _PlatformBadge({required this.platform});

  Color _getPlatformColor() {
    switch (platform.toLowerCase()) {
      case 'facebook':
        return const Color(0xFF1877F2);
      case 'instagram':
        return const Color(0xFFE4405F);
      case 'pinterest':
        return const Color(0xFFE60023);
      default:
        return Colors.grey;
    }
  }

  IconData _getPlatformIcon() {
    switch (platform.toLowerCase()) {
      case 'facebook':
        return Icons.facebook;
      case 'instagram':
        return Icons.photo_camera_rounded;
      case 'pinterest':
        return Icons.push_pin;
      default:
        return Icons.public;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: _getPlatformColor().withOpacity(0.12),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: _getPlatformColor().withOpacity(0.3), width: 1),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            _getPlatformIcon(),
            size: 11,
            color: _getPlatformColor(),
          ),
          const Gap(4),
          Text(
            platform,
            style: TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w700,
              color: _getPlatformColor(),
            ),
          ),
        ],
      ),
    );
  }
}
