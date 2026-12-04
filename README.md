# Absorb for Apple TV

This is a fork of [Absorb](https://github.com/pounat/absorb), an audiobookshelf client by Nathan Poulson. This README covers only what the fork adds: a native tvOS app. For everything else (features, installing the phone apps, translations, Android Auto), see the [upstream README](https://github.com/pounat/absorb#readme).

<p align="center">
  <img src="screenshots/tvos/home.png" width="400" alt="Home">
  &nbsp;
  <img src="screenshots/tvos/library.png" width="400" alt="Library">
</p>
<p align="center">
  <img src="screenshots/tvos/detail.png" width="400" alt="Book page">
  &nbsp;
  <img src="screenshots/tvos/now-playing.png" width="400" alt="Now Playing">
</p>

## Apple TV

The fork runs Absorb on Apple TV, with screens made for the Siri Remote in the style of the Apple TV and Music apps:

- A floating tab bar: Home, Library, Search, Settings
- A Home with the book you're on and your shelves
- A Library of books, series, authors and lists
- Book and podcast pages
- A Now Playing screen with chapters, scrubbing, speed, sleep timer and bookmarks
- Sign-in by scanning a QR code with the Absorb phone app, or by typing the details on the TV
- A Top Shelf that shows Continue Listening

It isn't on the App Store. Build it yourself or make an unsigned `.ipa` to sideload. The steps, and what isn't on Apple TV (downloads, the ebook reader, CarPlay and Siri), are in [`tvos/README.md`](tvos/README.md).

## Requirements

- An [audiobookshelf](https://www.audiobookshelf.org/) server (self-hosted)
- tvOS 15 or newer, built from source

## License

Copyright (C) 2026 Nathan Poulson

This program is free software: you can redistribute it and/or modify it under the terms of the GNU General Public License as published by the Free Software Foundation, either version 3 of the License, or (at your option) any later version.

This program is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE. See the GNU General Public License for more details.

You should have received a copy of the GNU General Public License along with this program. If not, see <https://www.gnu.org/licenses/>.
