# FlightDeck Companion

A personal Electronic Flight Bag (EFB) and flight-simulation companion for Microsoft Flight Simulator 2020.

FlightDeck Companion is a Windows desktop application built to complement Microsoft Flight Simulator 2020. It provides airport briefing functionality and simulator connectivity through SimConnect, bringing useful flight information into a dedicated desktop interface.

## Overview

FlightDeck Companion is designed for flight-simulation enthusiasts who want a convenient companion application while preparing for and conducting flights in MSFS 2020.

The goal is to provide a simple and accessible interface for airport information and simulator-related functionality without having to rely entirely on external applications.

## Features

### Airport Briefing
- Access airport briefing information.
- View relevant airport details.
- Review airport information when preparing for a flight.

### Simulator Connectivity
- Uses Microsoft SimConnect to communicate with MSFS 2020.
- Designed to operate alongside the simulator.
- Provides the foundation for simulator-connected features.

### Desktop Interface
- Windows desktop application.
- Dark-themed interface.
- WebView2-based interface components.
- Dedicated application window.

## System Requirements

| Requirement | Details |
|---|---|
| Operating System | Windows 10 or Windows 11 |
| Simulator | Microsoft Flight Simulator 2020 |
| Architecture | 64-bit Windows |
| Internet Connection | Recommended |
| WebView2 Runtime | Required if not already installed |
| .NET Runtime | As specified by the application |

**Note:** FlightDeck Companion is currently intended for Microsoft Flight Simulator 2020 only. MSFS 2024 is not supported.

## Installation

### 1. Download

Visit the GitHub Releases page:

https://github.com/PSD1424/FlightDeck-Companion/releases

Download the latest available FlightDeck Companion ZIP package.

### 2. Extract the files

1. Locate the downloaded ZIP file.
2. Right-click and select Extract All.
3. Choose a location for the application.

For example:

`C:\FlightDeck Companion\`

Keep all extracted files in the same folder. The application requires its supporting DLL files and configuration files to run.

### 3. Launch the application

1. Open the extracted folder.
2. Find `FlightDeckCompanion.exe`.
3. Double-click the executable to launch FlightDeck Companion.

### 4. Start Microsoft Flight Simulator

1. Launch Microsoft Flight Simulator 2020.
2. Load into a flight.
3. Open FlightDeck Companion.
4. Use the available application features.

## Microsoft Flight Simulator Integration

FlightDeck Companion uses SimConnect, the communication interface provided by Microsoft Flight Simulator.

SimConnect allows external applications to exchange information with the simulator. It is used as the foundation for FlightDeck Companion's simulator connectivity.

MSFS 2020 should be running when using features that require a simulator connection.

## Optional Software

FlightDeck Companion does not require additional flight-planning software. However, the following application can be useful alongside it.

### Little Navmap

Website: https://www.littlenavmap.org/

Little Navmap is a free flight-planning and navigation application for Microsoft Flight Simulator 2020.

It includes:

- Interactive aviation maps.
- Airport and runway information.
- Flight planning and route creation.
- Navigation aids and waypoints.
- Aircraft position tracking.
- Flight-plan visualization.

Little Navmap can be used alongside FlightDeck Companion to provide additional navigation and flight-planning capabilities.

**Installation:**

1. Visit the official Little Navmap website.
2. Download the Windows version.
3. Install and open the application.
4. Navigate to Tools → Connect to Flight Simulator.
5. Select Microsoft Flight Simulator 2020.
6. Connect to the simulator.

Little Navmap is completely optional and operates independently of FlightDeck Companion. No direct integration between the two applications is currently documented.

## Troubleshooting

### FlightDeck Companion does not open

- Make sure the ZIP archive was extracted correctly.
- Check that the required DLL files are present.
- Verify that the required .NET runtime is installed.
- Check whether Windows Security has blocked the application.

### Interface does not display correctly

- Make sure Microsoft Edge WebView2 Runtime is installed.
- Restart the application.
- Check for available Windows updates.

### SimConnect connection issues

- Make sure Microsoft Flight Simulator 2020 is running.
- Load into a flight before attempting simulator communication.
- Check that the SimConnect dependencies are present.
- Restart the simulator and application if necessary.

## Application Files

The downloadable package contains the application executable and its supporting dependencies.

| File | Description |
|---|---|
| `FlightDeckCompanion.exe` | Main application |
| `FlightDeckCompanion.dll` | Application library |
| `FlightDeckCompanion.deps.json` | Dependency information |
| `FlightDeckCompanion.runtimeconfig.json` | Runtime configuration |
| `SimConnect.dll` | SimConnect library |
| `Microsoft.FlightSimulator.SimConnect.dll` | Managed SimConnect library |
| `Microsoft.Web.WebView2.*` | WebView2 dependencies |
| `WebView2Loader.dll` | WebView2 loader |

Do not remove supporting files from the application directory.

## Development

FlightDeck Companion is an ongoing project. Development is focused on improving the application, expanding its functionality, and providing a more useful experience for Microsoft Flight Simulator 2020 users.

Feedback, suggestions, and bug reports are welcome.

## Disclaimer

FlightDeck Companion is an independent project and is not affiliated with, endorsed by, or developed by Microsoft or Asobo Studio.

The application is intended for flight simulation and educational purposes only. It is not designed or certified for real-world aviation operations or navigation.

## Links

- [GitHub Repository](https://github.com/PSD1424/FlightDeck-Companion)
- [Download Releases](https://github.com/PSD1424/FlightDeck-Companion/releases)
- [Little Navmap](https://www.littlenavmap.org/)
- [Microsoft Flight Simulator](https://www.flightsimulator.com/)

---

**FlightDeck Companion**  
A personal EFB for Microsoft Flight Simulator 2020.
