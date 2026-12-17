# AttributeViewer

  <img width="480" height="349" alt="2026-12-17_15-41-52-480x349" src="https://github.com/user-attachments/assets/33c2c676-9b60-4b27-8332-cc4ebbd54611" />

**AttributeViewer** is a macOS application for viewing file and folder metadata, media metadata, and Extended Attributes (EA).

It provides an easy way to inspect various file attributes and metadata, including filesystem information, image EXIF data, video and audio metadata, and extended attribute values.

**AI-Generated Application**

AttributeViewer was developed with the assistance of ChatGPT (OpenAI). The source code was generated with AI assistance and refined through testing and modifications by the developer.

## Features

### General Information

Displays basic file and folder information, including:

- File name and path
- File type and content type (UTType)
- File size
- Creation date and modification date
- Owner and group information
- POSIX permissions
- Hidden, directory, symbolic link, package, and executable status
- Filesystem file number and reference count

### Image Metadata

Displays image metadata using ImageIO and Spotlight.

Supported information includes:

- Image dimensions and pixel count
- Resolution and color information
- Color depth and alpha channel
- EXIF information
- Camera make and model
- Lens information
- Exposure settings
- ISO speed and focal length
- GPS coordinates
- Date and time information
- IPTC metadata

### Video Metadata

Displays video metadata using AVFoundation and Spotlight.

Supported information includes:

- Video title and description
- Duration
- Resolution
- Frame rate
- Video and audio bit rates
- Codec information
- Track counts
- Video track information
- Author, director, producer, and copyright information

### Audio Metadata

Displays audio metadata using AVFoundation and Spotlight.

Supported information includes:

- Title, album, artist, and album artist
- Composer and other metadata
- Duration
- Audio bit rate
- Sample rate
- Channel count
- Bit depth
- Audio format information
- Track and disc numbers
- Genre and copyright information

### Extended Attributes (EA)

Displays Extended Attributes attached to files and folders.

Each attribute is listed with its name, data type, and a preview of its value.

Supported value representations:

| Type | Display |
|---|---|
| String | UTF-8 text |
| PLIST | Property List converted to XML |
| DATA | Binary data displayed as a hexadecimal dump |

Binary data is displayed in a hexadecimal view with byte offsets and ASCII representation.

Extended Attributes are read-only. This application does not modify or delete them.

## User Interface

AttributeViewer provides five metadata views:

- **General** — Basic file and folder information
- **Image** — Image metadata
- **Video** — Video metadata
- **Audio** — Audio metadata
- **Extended Attributes** — Extended Attribute values

Select an attribute to display its complete value in the lower panel.

Values can be selected and copied. If no text is selected, the entire value is copied.

## File Operations

- Open a file
- Open a folder
- Drag and drop files or folders
- Open files and folders through the application icon
- Refresh metadata
- Copy selected values or complete values
- Export the currently displayed metadata as a tab-separated text file (TSV)

When multiple items are dropped or opened together, the application processes the first item.

## Keyboard Shortcuts

| Shortcut | Action |
|---|---|
| ⌘ O | Open File |
| ⌘ ⇧ O | Open Folder |
| ⌘ I | General Information |
| ⌘ P | Image |
| ⌘ M | Video |
| ⌘ ⇧ A | Audio |
| ⌘ E | Extended Attributes |
| ⌘ R | Refresh |
| ⌘ C | Copy Value |
| ⌘ S | Save Metadata as Text |
| ⌘ Q | Quit |

## Requirements

- macOS
- Xcode
- Swift

Open `AttributeViewer.xcodeproj` in Xcode and build the application.

## Notes

- AttributeViewer is designed as a metadata viewer, not a metadata editor.
- Extended Attributes are displayed without modifying the original data.
- Media metadata availability depends on the file format and the metadata actually stored in the file.
- Some metadata may not be available for every file.
- Access to certain files and folders may be restricted by macOS privacy and security permissions.

## License

See the repository for license information.
