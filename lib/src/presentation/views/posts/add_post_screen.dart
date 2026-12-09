import 'dart:typed_data';
import 'package:flutter/foundation.dart' show TargetPlatform;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gap/gap.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import 'package:image_picker/image_picker.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:google_generative_ai/google_generative_ai.dart';
import 'package:emoji_picker_flutter/emoji_picker_flutter.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:http/http.dart' as http;
import 'package:social_stream_next/src/core/theme/app_colors.dart';
import 'package:social_stream_next/src/core/utils/timezone_helper.dart';
import 'package:social_stream_next/src/core/config/env_config.dart';
import 'package:social_stream_next/src/data/services/social_api_service.dart';
import 'package:social_stream_next/src/data/services/cloudinary_service.dart';
import 'package:social_stream_next/src/data/providers/navigation_provider.dart';
import 'package:social_stream_next/src/presentation/views/main_navigation.dart';

class AddPostScreen extends ConsumerStatefulWidget {
  const AddPostScreen({super.key});

  @override
  ConsumerState<AddPostScreen> createState() => _AddPostScreenState();
}

class _AddPostScreenState extends ConsumerState<AddPostScreen> {
  final _captionController = TextEditingController();
  final ImagePicker _picker = ImagePicker();
  bool _schedulePost = false;
  DateTime _selectedDate = TimezoneHelper.now();
  TimeOfDay _selectedTime = TimeOfDay.fromDateTime(TimezoneHelper.now());
  XFile? _selectedMedia;
  Uint8List? _cachedImageBytes; // Cache image bytes to prevent blinking
  String? _draftMediaUrl; // URL for media loaded from draft
  bool _isGeneratingCaption = false;
  bool _isAnalyzingPost = false;
  List<ConnectedAccount> _connectedAccounts = [];
  bool _isLoadingAccounts = true;
  final Map<String, bool> _selectedPlatforms = {
    'facebook': false,
    'instagram': false,
    'pinterest': false,
  };

  bool get _isVideo {
    if (_selectedMedia == null) return false;
    final path = _selectedMedia!.path.toLowerCase();
    return path.endsWith('.mp4') ||
        path.endsWith('.mov') ||
        path.endsWith('.avi') ||
        path.endsWith('.mkv');
  }

  @override
  void initState() {
    super.initState();
    _loadConnectedAccounts();
  }

  @override
  void dispose() {
    _captionController.dispose();
    super.dispose();
  }

  Future<void> _loadConnectedAccounts() async {
    try {
      final accounts = await SocialApiService().getConnectedAccounts();
      setState(() {
        _connectedAccounts = accounts;
        _isLoadingAccounts = false;
        // Auto-select connected platforms
        for (var account in accounts) {
          _selectedPlatforms[account.platform] = true;
        }
      });
    } catch (e) {
      print('Error loading accounts: $e');
      setState(() => _isLoadingAccounts = false);
    }
  }

  Future<void> _selectImage() async {
    try {
      // Check and request permissions for Android 13+
      if (Theme.of(context).platform == TargetPlatform.android) {
        // For Android 13+ (API 33+), we need to request READ_MEDIA_IMAGES
        // For Android 12 and below, we need READ_EXTERNAL_STORAGE
        PermissionStatus status;

        // Try to request photos permission (works on Android 13+)
        status = await Permission.photos.request();

        // If photos permission is not available, try storage permission (Android 12 and below)
        if (!status.isGranted) {
          status = await Permission.storage.request();
        }

        if (!status.isGranted) {
          if (status.isPermanentlyDenied) {
            _showPermissionError(
                'Photo library access is required to select images. Please enable it in app settings.');
          } else {
            _showPermissionError(
                'Photo library access is required to select images.');
          }
          return;
        }
      }

      // Now pick the image
      final XFile? image = await _picker.pickImage(
        source: ImageSource.gallery,
        maxWidth: 1920,
        maxHeight: 1080,
        imageQuality: 85,
      );
      if (image != null) {
        final bytes = await image.readAsBytes();
        setState(() {
          _selectedMedia = image;
          _cachedImageBytes = bytes;
          _draftMediaUrl = null; // Clear draft URL when new media selected
        });
      }
    } on PlatformException catch (e) {
      if (e.code == 'photo_access_denied' ||
          e.code == 'photo_access_restricted') {
        _showPermissionError(
            'Photo library access is required to select images.');
      } else {
        _showError('Error selecting image: $e');
      }
    } catch (e) {
      _showError('Error selecting image: $e');
    }
  }

  Future<void> _selectVideo() async {
    try {
      // Check and request permissions for Android 13+
      if (Theme.of(context).platform == TargetPlatform.android) {
        // For Android 13+ (API 33+), we need to request READ_MEDIA_VIDEO
        // For Android 12 and below, we need READ_EXTERNAL_STORAGE
        PermissionStatus status;

        // Try to request videos permission (works on Android 13+)
        status = await Permission.videos.request();

        // If videos permission is not available, try storage permission (Android 12 and below)
        if (!status.isGranted) {
          status = await Permission.storage.request();
        }

        if (!status.isGranted) {
          if (status.isPermanentlyDenied) {
            _showPermissionError(
                'Video library access is required to select videos. Please enable it in app settings.');
          } else {
            _showPermissionError(
                'Video library access is required to select videos.');
          }
          return;
        }
      }

      // Now pick the video
      final XFile? video = await _picker.pickVideo(
        source: ImageSource.gallery,
        maxDuration: const Duration(minutes: 5),
      );
      if (video != null) {
        setState(() {
          _selectedMedia = video;
          _cachedImageBytes = null; // Clear cache for videos
          _draftMediaUrl = null; // Clear draft URL when new media selected
        });
      }
    } on PlatformException catch (e) {
      if (e.code == 'photo_access_denied' ||
          e.code == 'photo_access_restricted') {
        _showPermissionError(
            'Video library access is required to select videos.');
      } else {
        _showError('Error selecting video: $e');
      }
    } catch (e) {
      _showError('Error selecting video: $e');
    }
  }

  Future<void> _selectMedia() async {
    final result = await showModalBottomSheet<String>(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.image),
              title: const Text('Choose Image'),
              onTap: () => Navigator.pop(context, 'image'),
            ),
            ListTile(
              leading: const Icon(Icons.videocam),
              title: const Text('Choose Video'),
              onTap: () => Navigator.pop(context, 'video'),
            ),
          ],
        ),
      ),
    );

    if (result == 'image') {
      await _selectImage();
    } else if (result == 'video') {
      await _selectVideo();
    }
  }

  Future<String?> _uploadMediaToStorage(XFile file) async {
    try {
      print('📤 Starting upload to Cloudinary...');

      // Create Cloudinary service
      final cloudinaryService = CloudinaryService();

      // Upload media based on type
      final result = _isVideo
          ? await cloudinaryService.uploadVideoXFile(file)
          : await cloudinaryService.uploadImageXFile(file);

      print('✅ Media uploaded successfully: ${result.url}');
      return result.url;
    } catch (e) {
      print('❌ Error uploading media: $e');
      throw Exception('Failed to upload media: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.grey[50],
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        title: const Text(
          'Create Post',
          style: TextStyle(color: Colors.black87),
        ),
        leading: IconButton(
          icon: const Icon(Icons.close, color: Colors.black87),
          onPressed: () {
            // Go back to home tab (index 0)
            ref.read(navigationIndexProvider.notifier).setIndex(0);
          },
        ),
        actions: [
          TextButton(
            onPressed: _viewDrafts,
            child: const Text('Drafts'),
          ),
          TextButton(
            onPressed: _saveAsDraft,
            child: const Text('Save Draft'),
          ),
        ],
      ),
      body: SingleChildScrollView(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Media Picker Section
              _buildMediaPicker(),
              const Gap(24),

              // Caption Section
              _buildCaptionSection(),
              const Gap(24),

              // AI Caption Generator
              _buildAICaptionGenerator(),
              const Gap(24),

              // Platform Selection
              _buildPlatformSelection(),
              const Gap(24),

              // Schedule Section
              _buildScheduleSection(),
              const Gap(32),

              // Action Buttons
              _buildActionButtons(),
              const Gap(20),
            ],
          ),
        ),
      ),
    );
  }

  bool get _isDraftVideo {
    if (_draftMediaUrl == null) return false;
    final url = _draftMediaUrl!.toLowerCase();
    return url.endsWith('.mp4') ||
        url.endsWith('.mov') ||
        url.endsWith('.avi') ||
        url.endsWith('.mkv');
  }

  Widget _buildMediaPicker() {
    // Check if we have media from either selected file or draft URL
    final hasMedia = _selectedMedia != null || _draftMediaUrl != null;
    
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.05),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Media',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.bold,
            ),
          ),
          const Gap(16),
          if (!hasMedia)
            GestureDetector(
              onTap: _selectMedia,
              child: Container(
                height: 200,
                decoration: BoxDecoration(
                  color: Colors.grey[100],
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: Colors.grey[300]!,
                    width: 2,
                    style: BorderStyle.solid,
                  ),
                ),
                child: Center(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.add_photo_alternate_outlined,
                          size: 48, color: Colors.grey[600]),
                      const Gap(12),
                      Text(
                        'Tap to select image or video',
                        style: TextStyle(
                          color: Colors.grey[600],
                          fontSize: 14,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            )
          else
            Stack(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: _selectedMedia != null
                      ? (_isVideo
                          ? Container(
                              height: 200,
                              width: double.infinity,
                              color: Colors.black,
                              child: const Center(
                                child: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Icon(
                                      Icons.play_circle_outline,
                                      size: 64,
                                      color: Colors.white,
                                    ),
                                    Gap(8),
                                    Text(
                                      'Video selected',
                                      style: TextStyle(color: Colors.white),
                                    ),
                                  ],
                                ),
                              ),
                            )
                          : _cachedImageBytes != null
                              ? Image.memory(
                                  _cachedImageBytes!,
                                  height: 200,
                                  width: double.infinity,
                                  fit: BoxFit.cover,
                                )
                              : const SizedBox(
                                  height: 200,
                                  child: Center(child: CircularProgressIndicator()),
                                ))
                      : _draftMediaUrl != null
                          ? (_isDraftVideo
                              ? Container(
                                  height: 200,
                                  width: double.infinity,
                                  color: Colors.black,
                                  child: const Center(
                                    child: Column(
                                      mainAxisAlignment: MainAxisAlignment.center,
                                      children: [
                                        Icon(
                                          Icons.play_circle_outline,
                                          size: 64,
                                          color: Colors.white,
                                        ),
                                        Gap(8),
                                        Text(
                                          'Video from draft',
                                          style: TextStyle(color: Colors.white),
                                        ),
                                      ],
                                    ),
                                  ),
                                )
                              : _cachedImageBytes != null
                                  ? Image.memory(
                                      _cachedImageBytes!,
                                      height: 200,
                                      width: double.infinity,
                                      fit: BoxFit.cover,
                                    )
                                  : Image.network(
                                      _draftMediaUrl!,
                                      height: 200,
                                      width: double.infinity,
                                      fit: BoxFit.cover,
                                      errorBuilder: (context, error, stackTrace) {
                                        return Container(
                                          height: 200,
                                          color: Colors.grey[200],
                                          child: Center(
                                            child: Icon(Icons.broken_image, size: 48, color: Colors.grey[400]),
                                          ),
                                        );
                                      },
                                    ))
                          : const SizedBox(
                              height: 200,
                              child: Center(child: CircularProgressIndicator()),
                            ),
                ),
                Positioned(
                  top: 8,
                  right: 8,
                  child: IconButton(
                    icon: const Icon(Icons.close, color: Colors.white),
                    style: IconButton.styleFrom(
                      backgroundColor: Colors.black54,
                    ),
                    onPressed: () {
                      setState(() {
                        _selectedMedia = null;
                        _cachedImageBytes = null;
                        _draftMediaUrl = null;
                      });
                    },
                  ),
                ),
              ],
            ),
          const Gap(12),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _selectImage,
                  icon: const Icon(Icons.image),
                  label: const Text('Image'),
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                  ),
                ),
              ),
              const Gap(12),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _selectVideo,
                  icon: const Icon(Icons.videocam),
                  label: const Text('Video'),
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildCaptionSection() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.05),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text(
                'Caption',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                ),
              ),
              Text(
                '${_captionController.text.length}/2200',
                style: TextStyle(
                  fontSize: 12,
                  color: Colors.grey[600],
                ),
              ),
            ],
          ),
          const Gap(12),
          TextField(
            controller: _captionController,
            maxLines: 6,
            maxLength: 2200,
            onChanged: (value) => setState(() {}),
            decoration: InputDecoration(
              hintText: 'Write your caption here...',
              hintStyle: TextStyle(color: Colors.grey[400]),
              filled: true,
              fillColor: Colors.grey[50],
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide(color: Colors.grey[300]!),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide(color: Colors.grey[300]!),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide:
                    const BorderSide(color: AppColors.brandBlue, width: 2),
              ),
              counterText: '',
            ),
          ),
          const Gap(12),
          Wrap(
            spacing: 8,
            children: [
              IconButton(
                icon: const Icon(Icons.tag),
                onPressed: _addHashtag,
                tooltip: 'Add Hashtag',
                style: IconButton.styleFrom(
                  backgroundColor: Colors.grey[100],
                ),
              ),
              IconButton(
                icon: const Icon(Icons.location_on),
                onPressed: _addLocation,
                tooltip: 'Add Location',
                style: IconButton.styleFrom(
                  backgroundColor: Colors.grey[100],
                ),
              ),
              IconButton(
                icon: const Icon(Icons.emoji_emotions),
                onPressed: _addEmoji,
                tooltip: 'Add Emoji',
                style: IconButton.styleFrom(
                  backgroundColor: Colors.grey[100],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildAICaptionGenerator() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            const Color(0xFF00D4FF).withOpacity(0.1),
            const Color(0xFFB429F9).withOpacity(0.1),
          ],
        ),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.brandBlue.withOpacity(0.3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: AppColors.brandBlue.withOpacity(0.1),
                  borderRadius: BorderRadius.circular(8),
                ),
                child:
                    const Icon(Icons.auto_awesome, color: AppColors.brandBlue),
              ),
              const Gap(12),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'AI Post Assistant',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    Text(
                      'Generate captions and get AI insights for your post',
                      style: TextStyle(
                        fontSize: 12,
                        color: Colors.black54,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const Gap(12),
          ElevatedButton.icon(
            onPressed: _isGeneratingCaption ? null : _generateAICaption,
            icon: _isGeneratingCaption
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
                    ),
                  )
                : const Icon(Icons.auto_awesome),
            label: Text(
                _isGeneratingCaption ? 'Generating...' : 'Generate Caption'),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.brandBlue,
              foregroundColor: Colors.white,
              minimumSize: const Size(double.infinity, 44),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
          ),
          const Gap(10),
          OutlinedButton.icon(
            onPressed: _isAnalyzingPost ? null : _askAIAboutPost,
            icon: _isAnalyzingPost
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      valueColor:
                          AlwaysStoppedAnimation<Color>(AppColors.brandBlue),
                    ),
                  )
                : const Icon(Icons.insights, color: AppColors.brandBlue),
            label: Text(_isAnalyzingPost ? 'Analyzing...' : 'Post Insights'),
            style: OutlinedButton.styleFrom(
              foregroundColor: AppColors.brandBlue,
              minimumSize: const Size(double.infinity, 44),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
              side: BorderSide(color: AppColors.brandBlue.withOpacity(0.4)),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPlatformSelection() {
    if (_isLoadingAccounts) {
      return Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
        ),
        child: const Center(child: CircularProgressIndicator()),
      );
    }

    if (_connectedAccounts.isEmpty) {
      return Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
        ),
        child: const Center(
          child: Text('No connected accounts. Connect accounts in settings.'),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.05),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Select Platforms',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.bold,
            ),
          ),
          const Gap(8),
          Text(
            '${_connectedAccounts.length} connected account(s)',
            style: TextStyle(
              fontSize: 12,
              color: Colors.grey[600],
            ),
          ),
          const Gap(16),
          ..._connectedAccounts.map((account) {
            final platformData = _getPlatformData(account.platform);
            final isPinterest = account.platform.toLowerCase() == 'pinterest';
            return Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: _PlatformTile(
                platform: account.accountName,
                icon: platformData['icon'],
                color: platformData['color'],
                isSelected: _selectedPlatforms[account.platform] ?? false,
                isEnabled: !isPinterest, // Disable Pinterest
                onChanged: (value) {
                  if (!isPinterest) {
                    setState(() {
                      _selectedPlatforms[account.platform] = value;
                    });
                  }
                },
              ),
            );
          }),
        ],
      ),
    );
  }

  Widget _buildScheduleSection() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.05),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Schedule',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.bold,
            ),
          ),
          const Gap(16),
          Row(
            children: [
              Expanded(
                child: RadioListTile<bool>(
                  title: const Text('Post Now'),
                  value: false,
                  groupValue: _schedulePost,
                  onChanged: (value) {
                    setState(() {
                      _schedulePost = value!;
                    });
                  },
                  contentPadding: EdgeInsets.zero,
                ),
              ),
              Expanded(
                child: RadioListTile<bool>(
                  title: const Text('Schedule'),
                  value: true,
                  groupValue: _schedulePost,
                  onChanged: (value) {
                    setState(() {
                      _schedulePost = value!;
                    });
                  },
                  contentPadding: EdgeInsets.zero,
                ),
              ),
            ],
          ),
          if (_schedulePost) ...[
            const Gap(16),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _selectDate,
                    icon: const Icon(Icons.calendar_today),
                    label: Text(
                      '${_selectedDate.day}/${_selectedDate.month}/${_selectedDate.year}',
                    ),
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                    ),
                  ),
                ),
                const Gap(12),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _selectTime,
                    icon: const Icon(Icons.access_time),
                    label: Text(_selectedTime.format(context)),
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildActionButtons() {
    return Column(
      children: [
        SizedBox(
          width: double.infinity,
          height: 54,
          child: ElevatedButton(
            onPressed: _publishPost,
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.brandBlue,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            child: Text(
              _schedulePost ? 'Schedule Post' : 'Publish Now',
              style: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
        const Gap(12),
        SizedBox(
          width: double.infinity,
          height: 54,
          child: OutlinedButton.icon(
            onPressed: _previewPost,
            icon: const Icon(Icons.visibility),
            label: const Text('Preview'),
            style: OutlinedButton.styleFrom(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Future<void> _generateAICaption() async {
    if (_isGeneratingCaption) return;

    setState(() => _isGeneratingCaption = true);

    try {
      // Initialize Gemini AI
      final apiKey = EnvConfig.geminiApiKey;
      final model = GenerativeModel(
        model: 'gemini-2.5-flash',
        apiKey: apiKey,
      );

      // Build prompt based on context
      String prompt = 'Generate exactly 3 engaging social media captions';

      if (_captionController.text.isNotEmpty) {
        prompt += ' based on this context: "${_captionController.text}"';
      }

      if (_selectedMedia != null && !_isVideo) {
        prompt +=
            '. Analyze the provided image and create captions that relate to what you see in the image';
      } else if (_selectedMedia != null && _isVideo) {
        prompt += ' for a video post';
      }

      prompt +=
          '. Each caption should be creative, include relevant emojis, and be optimized for social media engagement. IMPORTANT: Return ONLY the 3 captions, one per line, with no introductory text, explanations, numbering, or any other text. Just the captions.';

      final content = <Content>[];

      // Add image if available (not video)
      if (_selectedMedia != null && !_isVideo) {
        final imageBytes = await _selectedMedia!.readAsBytes();
        content.add(Content.multi([
          TextPart(prompt),
          DataPart('image/jpeg', imageBytes),
        ]));
      } else {
        content.add(Content.text(prompt));
      }

      final response = await model.generateContent(content);

      if (response.text != null) {
        final captions = response.text!
            .split('\n')
            .map((line) => line.trim())
            .where((line) =>
                line.isNotEmpty &&
                    !line.toLowerCase().startsWith('here') &&
                    !line.toLowerCase().contains('caption') &&
                    line.length < 200 ||
                line.contains('✨') ||
                line.contains('🌟') ||
                line.contains('💫') ||
                line.contains('❤') ||
                line.contains('😊') ||
                line.contains('🎉'))
            .take(3)
            .toList();

        if (!mounted) return;

        showModalBottomSheet(
          context: context,
          isScrollControlled: true,
          backgroundColor: Colors.transparent,
          builder: (context) => _AICaptionBottomSheet(
            captions: captions.isNotEmpty
                ? captions
                : ['Generated caption unavailable'],
            onSelectCaption: (caption) {
              setState(() => _captionController.text = caption);
            },
            onRegenerate: _generateAICaption,
          ),
        );
      }
    } catch (e) {
      _showError('Failed to generate caption: $e');
    } finally {
      setState(() => _isGeneratingCaption = false);
    }
  }

  String _getMediaMimeType(String path) {
    final lower = path.toLowerCase();
    if (lower.endsWith('.png')) return 'image/png';
    if (lower.endsWith('.webp')) return 'image/webp';
    if (lower.endsWith('.gif')) return 'image/gif';
    if (lower.endsWith('.jpg') || lower.endsWith('.jpeg')) return 'image/jpeg';
    return 'application/octet-stream';
  }

  Future<void> _askAIAboutPost() async {
    if (_isAnalyzingPost) return;

    if (_selectedMedia == null) {
      _showError('Please upload an image first');
      return;
    }
    if (_isVideo) {
      _showError('Ask AI about post currently supports images only');
      return;
    }
    if (_captionController.text.trim().isEmpty) {
      _showError('Please write a caption first');
      return;
    }

    setState(() => _isAnalyzingPost = true);

    try {
      final apiKey = EnvConfig.geminiApiKey;
      final model = GenerativeModel(
        model: 'gemini-2.5-flash',
        apiKey: apiKey,
      );

      final caption = _captionController.text.trim();
      final prompt =
          'You are a social media strategist. Analyze this post draft and image.\n'
          'Caption draft: "$caption"\n\n'
          'Provide: \n'
          '1) Overall assessment (1-2 sentences)\n'
          '2) 6 actionable improvements to increase engagement/reach\n'
          '3) 10 relevant hashtags (mix broad + niche)\n'
          '4) CTA suggestion (1 line)\n'
          '5) Audience targeting suggestions (3 bullets)\n'
          '6) Potential reach factors (qualitative; no guarantees)\n'
          '7) Platform tips for Instagram, Facebook, Pinterest (1-2 bullets each)\n\n'
          'Format with clear section headings. Keep it concise and practical.';

      final imageBytes = await _selectedMedia!.readAsBytes();
      final mimeType = _getMediaMimeType(_selectedMedia!.name);

      final response = await model.generateContent([
        Content.multi([
          TextPart(prompt),
          DataPart(mimeType, imageBytes),
        ]),
      ]);

      final analysisText = response.text?.trim();
      if (!mounted) return;

      if (analysisText == null || analysisText.isEmpty) {
        _showError('AI analysis unavailable. Please try again.');
        return;
      }

      showModalBottomSheet(
        context: context,
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
        builder: (context) => _AIPostInsightsBottomSheet(
          analysisText: analysisText,
          onGenerateCaptions: () {
            Navigator.pop(context);
            _generateCaptionsFromInsights(analysisText);
          },
        ),
      );
    } catch (e) {
      _showError('Failed to analyze post: $e');
    } finally {
      if (mounted) {
        setState(() => _isAnalyzingPost = false);
      }
    }
  }

  Future<void> _generateCaptionsFromInsights(String insightsMarkdown) async {
    if (_isGeneratingCaption) return;

    setState(() => _isGeneratingCaption = true);

    try {
      final apiKey = EnvConfig.geminiApiKey;
      final model = GenerativeModel(
        model: 'gemini-2.5-flash',
        apiKey: apiKey,
      );

      final captionDraft = _captionController.text.trim();

      final prompt =
          'Using the insights/recommendations below, write exactly 3 improved final social media captions.\n'
          'Keep them engaging, natural, include relevant emojis, and optimized for reach/engagement.\n'
          'If useful, incorporate the intent of this draft caption: "$captionDraft"\n\n'
          'INSIGHTS (Markdown):\n$insightsMarkdown\n\n'
          'IMPORTANT: Return ONLY the 3 captions, one per line, with no numbering, headings, or extra text.';

      final content = <Content>[];
      if (_selectedMedia != null && !_isVideo) {
        final imageBytes = await _selectedMedia!.readAsBytes();
        final mimeType = _getMediaMimeType(_selectedMedia!.name);
        content.add(
          Content.multi([
            TextPart(prompt),
            DataPart(mimeType, imageBytes),
          ]),
        );
      } else {
        content.add(Content.text(prompt));
      }

      final response = await model.generateContent(content);

      final raw = response.text ?? '';
      final captions = raw
          .split('\n')
          .map((line) => line.trim())
          .where((line) => line.isNotEmpty)
          .take(3)
          .toList();

      if (!mounted) return;

      showModalBottomSheet(
        context: context,
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
        builder: (context) => _AICaptionBottomSheet(
          captions: captions.isNotEmpty
              ? captions
              : ['Generated caption unavailable'],
          onSelectCaption: (caption) {
            setState(() => _captionController.text = caption);
          },
          onRegenerate: () => _generateCaptionsFromInsights(insightsMarkdown),
        ),
      );
    } catch (e) {
      _showError('Failed to generate caption from insights: $e');
    } finally {
      if (mounted) {
        setState(() => _isGeneratingCaption = false);
      }
    }
  }

  void _showError(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: Colors.red,
      ),
    );
  }

  void _showPermissionError(String message) {
    if (!mounted) return;
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Permission Required'),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () {
              Navigator.pop(context);
              openAppSettings();
            },
            child: const Text('Open Settings'),
          ),
        ],
      ),
    );
  }

  void _navigateToHomeAfterPost() {
    if (!mounted) return;
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(builder: (context) => const MainNavigation()),
      (route) => false,
    );
  }

  Map<String, dynamic> _getPlatformData(String platform) {
    switch (platform.toLowerCase()) {
      case 'facebook':
        return {'icon': Icons.facebook, 'color': const Color(0xFF1877F2)};
      case 'instagram':
        return {'icon': Icons.camera_alt, 'color': const Color(0xFFE4405F)};
      case 'pinterest':
        return {'icon': Icons.push_pin, 'color': const Color(0xFFE60023)};
      default:
        return {'icon': Icons.share, 'color': Colors.grey};
    }
  }

  void _selectDate() async {
    final date = await showDatePicker(
      context: context,
      initialDate: _selectedDate,
      firstDate: TimezoneHelper.now(),
      lastDate: TimezoneHelper.now().add(const Duration(days: 365)),
    );
    if (date != null) {
      setState(() {
        _selectedDate = date;
      });
    }
  }

  void _selectTime() async {
    final time = await showTimePicker(
      context: context,
      initialTime: _selectedTime,
    );
    if (time != null) {
      setState(() {
        _selectedTime = time;
      });
    }
  }

  Future<void> _publishPost() async {
    // Validation
    if (_captionController.text.trim().isEmpty) {
      _showError('Please enter a caption');
      return;
    }

    final selectedPlatforms = _selectedPlatforms.entries
        .where((e) => e.value)
        .map((e) => e.key)
        .toList();

    if (selectedPlatforms.isEmpty) {
      _showError('Please select at least one platform');
      return;
    }

    // Instagram only accepts posts with an image or video
    if (selectedPlatforms.contains('instagram') &&
        _selectedMedia == null &&
        _draftMediaUrl == null) {
      _showError('Instagram needs an image or video. Add media or unselect Instagram.');
      return;
    }

    // Show loading dialog
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => const Center(
        child: Card(
          child: Padding(
            padding: EdgeInsets.all(20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                CircularProgressIndicator(),
                Gap(16),
                Text('Publishing your post...'),
                Gap(4),
                Text(
                  'Videos can take a few minutes',
                  style: TextStyle(fontSize: 12, color: Colors.grey),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    try {
      // Prepare scheduled date/time
      DateTime? scheduledDateTime;
      if (_schedulePost) {
        // Create DateTime in device's local timezone
        // The DateTime constructor creates a DateTime in the device's local timezone
        final localDateTime = DateTime(
          _selectedDate.year,
          _selectedDate.month,
          _selectedDate.day,
          _selectedTime.hour,
          _selectedTime.minute,
        );
        // Convert to UTC using the built-in toUtc() method
        // This properly handles the device's timezone offset
        scheduledDateTime = localDateTime.toUtc();
      }

      // Upload media to Firebase Storage if present, or use draft media URL
      String? mediaUrl;
      if (_selectedMedia != null) {
        try {
          print('📤 Uploading media to Firebase Storage...');
          mediaUrl = await _uploadMediaToStorage(_selectedMedia!);
          print('✅ Media uploaded successfully');
        } catch (storageError) {
          // Close loading dialog
          if (mounted) Navigator.pop(context);

          if (!mounted) return;

          // Ask user if they want to continue without media
          final continueWithoutMedia = await showDialog<bool>(
            context: context,
            builder: (context) => AlertDialog(
              title: const Row(
                children: [
                  Icon(Icons.warning, color: Colors.orange),
                  Gap(8),
                  Text('Upload Failed'),
                ],
              ),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Failed to upload media to Firebase Storage:'),
                  const Gap(8),
                  Text(
                    storageError.toString().replaceFirst('Exception: ', ''),
                    style: const TextStyle(fontSize: 12, color: Colors.red),
                  ),
                  const Gap(16),
                  const Text(
                      'Would you like to post without media (text only)?'),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context, false),
                  child: const Text('Cancel'),
                ),
                ElevatedButton(
                  onPressed: () => Navigator.pop(context, true),
                  child: const Text('Post Without Media'),
                ),
              ],
            ),
          );

          if (continueWithoutMedia != true) {
            return; // User cancelled
          }

          if (selectedPlatforms.contains('instagram')) {
            _showError('Instagram needs an image or video, so it cannot be posted without media.');
            return;
          }

          // Continue without media - show loading again
          if (!mounted) return;
          showDialog(
            context: context,
            barrierDismissible: false,
            builder: (context) => const Center(
              child: Card(
                child: Padding(
                  padding: EdgeInsets.all(20),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      CircularProgressIndicator(),
                      Gap(16),
                      Text('Publishing your post...'),
                    ],
                  ),
                ),
              ),
            ),
          );
        }
      } else if (_draftMediaUrl != null) {
        // Use the draft media URL if no new media was selected
        mediaUrl = _draftMediaUrl;
        print('📎 Using draft media URL: $mediaUrl');
      }

      // Publish to social media
      final result = await SocialApiService().publishPost(
        caption: _captionController.text.trim(),
        mediaUrl: mediaUrl,
        platforms: selectedPlatforms,
        scheduledDate: scheduledDateTime,
      );

      // Close loading dialog
      if (!mounted) return;
      Navigator.of(context).pop();

      // Wait a frame to ensure dialog is fully closed
      await Future.delayed(const Duration(milliseconds: 100));
      if (!mounted) return;

      // Show results
      final bool success = result['success'] == true;
      final bool scheduled = result['data']?['scheduled'] == true;
      final List? results = result['data']?['results'];
      final List? errors = result['data']?['errors'];

      if (success) {
        // Handle scheduled posts
        if (scheduled) {
          await showDialog(
            context: context,
            builder: (dialogContext) => AlertDialog(
              title: const Row(
                children: [
                  Icon(Icons.schedule, color: Colors.blue),
                  Gap(8),
                  Text('Post Scheduled'),
                ],
              ),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(scheduledDateTime != null
                      ? 'Post scheduled for ${TimezoneHelper.formatDisplay(scheduledDateTime)}'
                      : (result['message'] ?? 'Your post has been scheduled')),
                  const Gap(16),
                  const Text(
                    'The post will be automatically published at the scheduled time.',
                    style: TextStyle(fontSize: 12, color: Colors.grey),
                  ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () {
                    Navigator.pop(dialogContext); // Close dialog only
                  },
                  child: const Text('OK'),
                ),
              ],
            ),
          );
          // After dialog closes, go to Home screen
          _navigateToHomeAfterPost();
          return;
        }

        // Handle immediate posts
        final successCount = results?.length ?? 0;
        final errorCount = errors?.length ?? 0;

        String message = 'Published to $successCount platform(s)';

        if (errorCount > 0) {
          message += '\nFailed on $errorCount platform(s)';
        }

        await showDialog(
          context: context,
          builder: (dialogContext) => AlertDialog(
            title: Row(
              children: [
                Icon(
                  successCount > 0 ? Icons.check_circle : Icons.warning,
                  color: successCount > 0 ? Colors.green : Colors.orange,
                ),
                const Gap(8),
                Text(successCount > 0 ? 'Success' : 'Partial Success'),
              ],
            ),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(message),
                if (errors != null && errors.isNotEmpty) ...[
                  const Gap(16),
                  const Text(
                    'Errors:',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                  ...errors.map((error) => Text(
                        '• ${error['platform']}: ${error['error']}',
                        style: const TextStyle(fontSize: 12, color: Colors.red),
                      )),
                ],
              ],
            ),
            actions: [
              TextButton(
                onPressed: () {
                  Navigator.pop(dialogContext); // Close dialog only
                },
                child: const Text('OK'),
              ),
            ],
          ),
        );
        // After dialog closes, go to Home screen
        _navigateToHomeAfterPost();
      } else {
        _showError(result['message'] ?? 'Failed to publish post');
      }
    } catch (e) {
      // Close loading dialog
      if (mounted) Navigator.of(context).pop();
      _showError('Error: ${e.toString()}');
    }
  }

  void _previewPost() {
    // Show preview dialog
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Post Preview'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (_selectedMedia != null)
                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: _isVideo
                      ? Container(
                          height: 200,
                          width: double.infinity,
                          color: Colors.black,
                          child: const Center(
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(
                                  Icons.play_circle_outline,
                                  size: 64,
                                  color: Colors.white,
                                ),
                                Gap(8),
                                Text(
                                  'Video selected',
                                  style: TextStyle(color: Colors.white),
                                ),
                              ],
                            ),
                          ),
                        )
                      : FutureBuilder<Uint8List>(
                          future: _selectedMedia!.readAsBytes(),
                          builder: (context, snapshot) {
                            if (!snapshot.hasData) {
                              return const SizedBox(
                                height: 200,
                                child:
                                    Center(child: CircularProgressIndicator()),
                              );
                            }
                            return Image.memory(
                              snapshot.data!,
                              height: 200,
                              width: double.infinity,
                              fit: BoxFit.cover,
                            );
                          },
                        ),
                ),
              if (_selectedMedia != null) const Gap(12),
              Text(
                _captionController.text,
                style: const TextStyle(fontSize: 14),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  void _addEmoji() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (context) => SizedBox(
        height: MediaQuery.of(context).size.height * 0.6,
        child: EmojiPicker(
          onEmojiSelected: (category, emoji) {
            final text = _captionController.text;
            final selection = _captionController.selection;
            final newText = text.replaceRange(
              selection.start,
              selection.end,
              emoji.emoji,
            );
            setState(() {
              _captionController.text = newText;
              _captionController.selection = TextSelection.collapsed(
                offset: selection.start + emoji.emoji.length,
              );
            });
          },
          config: const Config(
            height: 256,
            checkPlatformCompatibility: true,
            emojiViewConfig: EmojiViewConfig(
              emojiSizeMax: 28,
            ),
          ),
        ),
      ),
    );
  }

  void _addHashtag() {
    showDialog(
      context: context,
      builder: (context) {
        final hashtagController = TextEditingController();
        return AlertDialog(
          title: const Text('Add Hashtag'),
          content: TextField(
            controller: hashtagController,
            decoration: const InputDecoration(
              hintText: 'Enter hashtag (without #)',
              prefixText: '#',
            ),
            autofocus: true,
            onSubmitted: (value) {
              if (value.isNotEmpty) {
                final hashtag = '#${value.trim().replaceAll(' ', '')}';
                final text = _captionController.text;
                final newText = text.isEmpty ? hashtag : '$text $hashtag';
                setState(() {
                  _captionController.text = newText;
                  _captionController.selection = TextSelection.collapsed(
                    offset: newText.length,
                  );
                });
                Navigator.pop(context);
              }
            },
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            TextButton(
              onPressed: () {
                final value = hashtagController.text.trim();
                if (value.isNotEmpty) {
                  final hashtag = '#${value.replaceAll(' ', '')}';
                  final text = _captionController.text;
                  final newText = text.isEmpty ? hashtag : '$text $hashtag';
                  setState(() {
                    _captionController.text = newText;
                    _captionController.selection = TextSelection.collapsed(
                      offset: newText.length,
                    );
                  });
                  Navigator.pop(context);
                }
              },
              child: const Text('Add'),
            ),
          ],
        );
      },
    );
  }

  void _addLocation() {
    showDialog(
      context: context,
      builder: (context) {
        final locationController = TextEditingController();
        return AlertDialog(
          title: const Text('Add Location'),
          content: TextField(
            controller: locationController,
            decoration: const InputDecoration(
              hintText: 'Enter location',
              prefixIcon: Icon(Icons.location_on),
            ),
            autofocus: true,
            onSubmitted: (value) {
              if (value.isNotEmpty) {
                final location = '📍 ${value.trim()}';
                final text = _captionController.text;
                final newText = text.isEmpty ? location : '$text\n$location';
                setState(() {
                  _captionController.text = newText;
                  _captionController.selection = TextSelection.collapsed(
                    offset: newText.length,
                  );
                });
                Navigator.pop(context);
              }
            },
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            TextButton(
              onPressed: () {
                final value = locationController.text.trim();
                if (value.isNotEmpty) {
                  final location = '📍 $value';
                  final text = _captionController.text;
                  final newText = text.isEmpty ? location : '$text\n$location';
                  setState(() {
                    _captionController.text = newText;
                    _captionController.selection = TextSelection.collapsed(
                      offset: newText.length,
                    );
                  });
                  Navigator.pop(context);
                }
              },
              child: const Text('Add'),
            ),
          ],
        );
      },
    );
  }

  Future<void> _viewDrafts() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      _showError('Please login to view drafts');
      return;
    }

    try {
      final draftsSnapshot = await FirebaseFirestore.instance
          .collection('users')
          .doc(user.uid)
          .collection('drafts')
          .orderBy('createdAt', descending: true)
          .get();

      if (!mounted) return;

      if (draftsSnapshot.docs.isEmpty) {
        showModalBottomSheet(
          context: context,
          isScrollControlled: true,
          shape: const RoundedRectangleBorder(
            borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
          ),
          builder: (context) => Container(
            padding: const EdgeInsets.all(32),
            height: 250,
            child: Column(
              children: [
                Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: Colors.grey[300],
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                const Gap(24),
                Container(
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    color: Colors.grey[100],
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    Icons.drafts_outlined,
                    size: 48,
                    color: Colors.grey[400],
                  ),
                ),
                const Gap(16),
                Text(
                  'No Drafts Saved',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w600,
                    color: Colors.grey[700],
                  ),
                ),
                const Gap(8),
                Text(
                  'Your saved drafts will appear here',
                  style: TextStyle(
                    fontSize: 14,
                    color: Colors.grey[500],
                  ),
                ),
              ],
            ),
          ),
        );
        return;
      }

      showModalBottomSheet(
        context: context,
        isScrollControlled: true,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
        ),
        builder: (context) => FractionallySizedBox(
          heightFactor: 0.75,
          child: Column(
            children: [
              const Gap(12),
              Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: Colors.grey[300],
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(20),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Saved Drafts',
                      style: TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.bold,
                        color: Colors.grey[800],
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                      decoration: BoxDecoration(
                        color: AppColors.brandBlue.withOpacity(0.1),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Text(
                        '${draftsSnapshot.docs.length} drafts',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: AppColors.brandBlue,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Divider(height: 1, color: Colors.grey[200]),
              Expanded(
                child: ListView.builder(
                  padding: const EdgeInsets.all(16),
                  itemCount: draftsSnapshot.docs.length,
                  itemBuilder: (context, index) {
                    final draft = draftsSnapshot.docs[index];
                    final data = draft.data();
                    final caption = data['caption'] as String? ?? '';
                    final mediaUrl = data['mediaUrl'] as String?;
                    final createdAt = (data['createdAt'] as Timestamp?)?.toDate();
                    final platforms = data['platforms'] as List? ?? [];
                    final isVideo = mediaUrl != null && (
                        mediaUrl.toLowerCase().endsWith('.mp4') ||
                        mediaUrl.toLowerCase().endsWith('.mov') ||
                        mediaUrl.toLowerCase().endsWith('.avi'));

                    return Container(
                      margin: const EdgeInsets.only(bottom: 12),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: Colors.grey[200]!),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withOpacity(0.03),
                            blurRadius: 8,
                            offset: const Offset(0, 2),
                          ),
                        ],
                      ),
                      child: Material(
                        color: Colors.transparent,
                        child: InkWell(
                          borderRadius: BorderRadius.circular(16),
                          onTap: () async {
                            Navigator.pop(context);
                            await _loadDraft(data, mediaUrl);
                          },
                          child: Padding(
                            padding: const EdgeInsets.all(16),
                            child: Row(
                              children: [
                                // Media thumbnail
                                Container(
                                  width: 70,
                                  height: 70,
                                  decoration: BoxDecoration(
                                    color: Colors.grey[100],
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  clipBehavior: Clip.hardEdge,
                                  child: mediaUrl != null
                                      ? Stack(
                                          fit: StackFit.expand,
                                          children: [
                                            isVideo
                                                ? Container(
                                                    color: Colors.black,
                                                    child: const Center(
                                                      child: Icon(
                                                        Icons.play_circle_outline,
                                                        color: Colors.white,
                                                        size: 32,
                                                      ),
                                                    ),
                                                  )
                                                : Image.network(
                                                    mediaUrl,
                                                    fit: BoxFit.cover,
                                                    errorBuilder: (_, __, ___) => Icon(
                                                      Icons.image,
                                                      color: Colors.grey[400],
                                                      size: 32,
                                                    ),
                                                  ),
                                          ],
                                        )
                                      : Icon(
                                          Icons.article_outlined,
                                          color: Colors.grey[400],
                                          size: 32,
                                        ),
                                ),
                                const Gap(14),
                                // Content
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        caption.isEmpty ? 'Untitled Draft' : caption,
                                        style: const TextStyle(
                                          fontSize: 15,
                                          fontWeight: FontWeight.w600,
                                          color: Colors.black87,
                                        ),
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                      const Gap(6),
                                      // Platform badges
                                      if (platforms.isNotEmpty)
                                        Wrap(
                                          spacing: 4,
                                          children: platforms.take(3).map<Widget>((p) {
                                            return Container(
                                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                              decoration: BoxDecoration(
                                                color: _getPlatformColor(p.toString()).withOpacity(0.1),
                                                borderRadius: BorderRadius.circular(10),
                                              ),
                                              child: Text(
                                                _capitalizePlatform(p.toString()),
                                                style: TextStyle(
                                                  fontSize: 11,
                                                  fontWeight: FontWeight.w600,
                                                  color: _getPlatformColor(p.toString()),
                                                ),
                                              ),
                                            );
                                          }).toList(),
                                        ),
                                      const Gap(6),
                                      Row(
                                        children: [
                                          Icon(Icons.access_time, size: 12, color: Colors.grey[500]),
                                          const Gap(4),
                                          Text(
                                            createdAt != null
                                                ? '${createdAt.day}/${createdAt.month}/${createdAt.year} at ${TimezoneHelper.hour12(createdAt.hour)}:${createdAt.minute.toString().padLeft(2, '0')} ${createdAt.hour >= 12 ? 'PM' : 'AM'}'
                                                : 'Unknown date',
                                            style: TextStyle(
                                              fontSize: 12,
                                              color: Colors.grey[500],
                                            ),
                                          ),
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                                // Delete button
                                IconButton(
                                  icon: Icon(Icons.delete_outline, color: Colors.red[400]),
                                  onPressed: () async {
                                    final confirm = await showDialog<bool>(
                                      context: context,
                                      builder: (context) => AlertDialog(
                                        shape: RoundedRectangleBorder(
                                          borderRadius: BorderRadius.circular(16),
                                        ),
                                        title: const Text('Delete Draft'),
                                        content: const Text('Are you sure you want to delete this draft?'),
                                        actions: [
                                          TextButton(
                                            onPressed: () => Navigator.pop(context, false),
                                            child: const Text('Cancel'),
                                          ),
                                          TextButton(
                                            onPressed: () => Navigator.pop(context, true),
                                            style: TextButton.styleFrom(foregroundColor: Colors.red),
                                            child: const Text('Delete'),
                                          ),
                                        ],
                                      ),
                                    );
                                    if (confirm == true) {
                                      await draft.reference.delete();
                                      if (mounted) {
                                        ScaffoldMessenger.of(context).showSnackBar(
                                          const SnackBar(
                                            content: Text('Draft deleted'),
                                            backgroundColor: Colors.red,
                                          ),
                                        );
                                        Navigator.pop(context);
                                        _viewDrafts(); // Refresh the list
                                      }
                                    }
                                  },
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      );
    } catch (e) {
      _showError('Failed to load drafts: $e');
    }
  }

  Color _getPlatformColor(String platform) {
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

  String _capitalizePlatform(String platform) {
    if (platform.isEmpty) return platform;
    return platform[0].toUpperCase() + platform.substring(1).toLowerCase();
  }

  Future<void> _loadDraft(
      Map<String, dynamic> draftData, String? mediaUrl) async {
    try {
      // Load caption
      setState(() {
        _captionController.text = draftData['caption'] as String? ?? '';
      });

      // Load platforms
      final platforms = draftData['platforms'] as List?;
      if (platforms != null) {
        setState(() {
          for (var key in _selectedPlatforms.keys) {
            _selectedPlatforms[key] = platforms.contains(key);
          }
        });
      }

      // Load schedule info
      final scheduled = draftData['scheduled'] as bool? ?? false;
      setState(() {
        _schedulePost = scheduled;
      });

      if (scheduled && draftData['scheduledDate'] != null) {
        final timestamp = draftData['scheduledDate'] as Timestamp;
        final dateTime = timestamp.toDate();
        setState(() {
          _selectedDate = dateTime;
          _selectedTime = TimeOfDay.fromDateTime(dateTime);
        });
      }

      // Load media if available
      if (mediaUrl != null && mediaUrl.isNotEmpty) {
        // Show loading indicator
        showDialog(
          context: context,
          barrierDismissible: false,
          builder: (context) => const Center(
            child: CircularProgressIndicator(),
          ),
        );
        
        try {
          // Download the image from URL
          final response = await http.get(Uri.parse(mediaUrl));
          if (mounted) Navigator.pop(context); // Close loading dialog
          
          if (response.statusCode == 200) {
            final bytes = response.bodyBytes;
            final isVideo = mediaUrl.toLowerCase().endsWith('.mp4') ||
                mediaUrl.toLowerCase().endsWith('.mov') ||
                mediaUrl.toLowerCase().endsWith('.avi');
            
            // Store the URL and bytes for display
            // We'll use _draftMediaUrl to display the image from network
            // and _cachedImageBytes for the actual data when posting
            setState(() {
              _draftMediaUrl = mediaUrl;
              _cachedImageBytes = isVideo ? null : bytes;
              // Clear _selectedMedia since we're loading from URL
              _selectedMedia = null;
            });
            
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text('Draft loaded successfully with media'),
                backgroundColor: Colors.green,
              ),
            );
          } else {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text('Draft loaded. Could not load media from URL.'),
                duration: Duration(seconds: 3),
              ),
            );
          }
        } catch (e) {
          if (mounted) Navigator.pop(context); // Close loading dialog
          print('Error loading media from URL: $e');
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Draft loaded. Media could not be loaded.'),
              duration: Duration(seconds: 3),
            ),
          );
        }
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Draft loaded successfully'),
          ),
        );
      }
    } catch (e) {
      _showError('Failed to load draft: $e');
    }
  }

  Future<void> _saveAsDraft() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      _showError('Please login to save drafts');
      return;
    }

    if (_captionController.text.trim().isEmpty && _selectedMedia == null) {
      _showError('Cannot save empty draft');
      return;
    }

    try {
      // Upload media if present
      String? mediaUrl;
      if (_selectedMedia != null) {
        showDialog(
          context: context,
          barrierDismissible: false,
          builder: (context) => const Center(
            child: Card(
              child: Padding(
                padding: EdgeInsets.all(20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    CircularProgressIndicator(),
                    Gap(16),
                    Text('Saving draft...'),
                  ],
                ),
              ),
            ),
          ),
        );

        try {
          mediaUrl = await _uploadMediaToStorage(_selectedMedia!);
        } catch (e) {
          if (mounted) Navigator.pop(context);
          final continueWithoutMedia = await showDialog<bool>(
            context: context,
            builder: (context) => AlertDialog(
              title: const Text('Upload Failed'),
              content: const Text(
                  'Failed to upload media. Save draft without media?'),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context, false),
                  child: const Text('Cancel'),
                ),
                TextButton(
                  onPressed: () => Navigator.pop(context, true),
                  child: const Text('Save Without Media'),
                ),
              ],
            ),
          );

          if (continueWithoutMedia != true) return;

          if (!mounted) return;
          showDialog(
            context: context,
            barrierDismissible: false,
            builder: (context) => const Center(
              child: Card(
                child: Padding(
                  padding: EdgeInsets.all(20),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      CircularProgressIndicator(),
                      Gap(16),
                      Text('Saving draft...'),
                    ],
                  ),
                ),
              ),
            ),
          );
        }
      }

      final selectedPlatforms = _selectedPlatforms.entries
          .where((e) => e.value)
          .map((e) => e.key)
          .toList();

      DateTime? scheduledDateTime;
      if (_schedulePost) {
        scheduledDateTime = DateTime(
          _selectedDate.year,
          _selectedDate.month,
          _selectedDate.day,
          _selectedTime.hour,
          _selectedTime.minute,
        );
      }

      await FirebaseFirestore.instance
          .collection('users')
          .doc(user.uid)
          .collection('drafts')
          .add({
        'caption': _captionController.text.trim(),
        'mediaUrl': mediaUrl,
        'platforms': selectedPlatforms,
        'scheduled': _schedulePost,
        'scheduledDate': scheduledDateTime != null
            ? Timestamp.fromDate(scheduledDateTime)
            : null,
        'createdAt': FieldValue.serverTimestamp(),
      });

      if (!mounted) return;
      if (_selectedMedia != null)
        Navigator.pop(context); // Close loading dialog

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Draft saved successfully'),
          backgroundColor: Colors.green,
        ),
      );
    } catch (e) {
      if (mounted && _selectedMedia != null) Navigator.pop(context);
      _showError('Failed to save draft: $e');
    }
  }
}

class _PlatformTile extends StatelessWidget {
  final String platform;
  final IconData icon;
  final Color color;
  final bool isSelected;
  final bool isEnabled;
  final ValueChanged<bool> onChanged;

  const _PlatformTile({
    required this.platform,
    required this.icon,
    required this.color,
    required this.isSelected,
    this.isEnabled = true,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Opacity(
      opacity: isEnabled ? 1.0 : 0.5,
      child: Container(
        decoration: BoxDecoration(
          color: isSelected ? color.withOpacity(0.1) : Colors.grey[50],
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: isSelected ? color : Colors.grey[300]!,
            width: 2,
          ),
        ),
        child: CheckboxListTile(
          value: isSelected,
          onChanged: isEnabled ? (value) => onChanged(value ?? false) : null,
          title: Text(
            platform,
            style: TextStyle(
              fontWeight: FontWeight.w600,
              color: isSelected ? color : Colors.black87,
            ),
          ),
          secondary: Icon(icon, color: color),
          activeColor: color,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
      ),
    );
  }
}

class _AICaptionBottomSheet extends StatelessWidget {
  final List<String> captions;
  final Function(String) onSelectCaption;
  final VoidCallback onRegenerate;

  const _AICaptionBottomSheet({
    required this.captions,
    required this.onSelectCaption,
    required this.onRegenerate,
  });

  @override
  Widget build(BuildContext context) {
    return FractionallySizedBox(
      heightFactor: 0.78,
      child: Container(
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: AppColors.brandBlue.withOpacity(0.1),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: const Icon(
                        Icons.auto_awesome,
                        color: AppColors.brandBlue,
                      ),
                    ),
                    const Gap(12),
                    const Expanded(
                      child: Text(
                        'AI Generated Captions',
                        style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close),
                      onPressed: () => Navigator.pop(context),
                    ),
                  ],
                ),
                const Gap(8),
                const Text(
                  'Select a caption or regenerate for more options',
                  style: TextStyle(
                    fontSize: 14,
                    color: Colors.black54,
                  ),
                ),
                const Gap(16),
                Expanded(
                  child: ListView.separated(
                    itemCount: captions.length,
                    separatorBuilder: (_, __) => const Gap(12),
                    itemBuilder: (context, index) {
                      final caption = captions[index];
                      return GestureDetector(
                        onTap: () {
                          onSelectCaption(caption);
                          Navigator.pop(context);
                        },
                        child: Container(
                          padding: const EdgeInsets.all(16),
                          decoration: BoxDecoration(
                            color: Colors.grey[50],
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: Colors.grey[300]!),
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  caption,
                                  style: const TextStyle(fontSize: 14),
                                ),
                              ),
                              const Icon(Icons.arrow_forward_ios, size: 16),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
                const Gap(16),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: () {
                      Navigator.pop(context);
                      onRegenerate();
                    },
                    icon: const Icon(Icons.refresh),
                    label: const Text('Regenerate'),
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 14),
                    ),
                  ),
                ),
                Gap(MediaQuery.of(context).viewInsets.bottom),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _AIPostInsightsBottomSheet extends StatelessWidget {
  final String analysisText;
  final VoidCallback onGenerateCaptions;

  const _AIPostInsightsBottomSheet({
    required this.analysisText,
    required this.onGenerateCaptions,
  });

  @override
  Widget build(BuildContext context) {
    return FractionallySizedBox(
      heightFactor: 0.88,
      child: Container(
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: AppColors.brandBlue.withOpacity(0.1),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Icon(Icons.insights, color: AppColors.brandBlue),
                ),
                const Gap(12),
                const Expanded(
                  child: Text(
                    'AI Post Insights',
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.close),
                  onPressed: () => Navigator.pop(context),
                ),
              ],
            ),
            const Gap(8),
            const Text(
              'Suggestions, recommendations, and reach factors for your post.',
              style: TextStyle(
                fontSize: 14,
                color: Colors.black54,
              ),
            ),
            const Gap(16),
            Expanded(
              child: SingleChildScrollView(
                child: SelectionArea(
                  child: MarkdownBody(
                    data: analysisText,
                    styleSheet: MarkdownStyleSheet.fromTheme(
                      Theme.of(context),
                    ).copyWith(
                      p: const TextStyle(fontSize: 14, height: 1.4),
                      listBullet: const TextStyle(fontSize: 14, height: 1.4),
                    ),
                  ),
                ),
              ),
            ),
            const Gap(12),
            SizedBox(
              width: double.infinity,
              height: 48,
              child: ElevatedButton.icon(
                onPressed: onGenerateCaptions,
                icon: const Icon(Icons.auto_awesome),
                label: const Text('Generate captions from insights'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.brandBlue,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
            ),
            Gap(MediaQuery.of(context).viewInsets.bottom),
          ],
        ),
      ),
    );
  }
}
