# Mandi Trader - Agricultural Trading Management App

**Mobile Application | Flutter, Firebase, SQLite**

Offline-first mobile application for agricultural wholesale market traders to manage inventory, sales, and settlements in real-world mandi (market) environments.

## Overview
This application is designed for traders operating in high-volume agricultural markets where network reliability is inconsistent. It prioritizes offline operation with local persistence while maintaining cloud connectivity for authentication and future data synchronization.

## Features Implemented
- Architected complex FIFO inventory system for buy/sell operations with automatic lot tracking
- Implemented offline-first architecture using SQLite as primary storage with Firebase connectivity
- Built automatic commission calculation and supplier settlement system based on mandi business rules
- Created multi-user authentication system with Google Sign-In and per-user data isolation
- Designed intuitive workflow separating buy, sell, and payment operations for operational clarity

## Project Status
**Production-ready core system completed. Firestore cloud data synchronization pending implementation.**

## Key Achievement
Delivered a production-ready system capable of handling real trading operations with accurate financial calculations.

## Tech Stack
Flutter, Dart, SQLite, Firebase, Firestore, Google Authentication
