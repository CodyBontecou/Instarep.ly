# 402 Error Response Flow - Visual Diagrams

## 1. Request to Error Display Flow

```
┌────────────────────────────────────────────────────────────────────┐
│ KEYBOARD EXTENSION                                                 │
│                                                                    │
│  User Types Comment & Presses "Generate Reply"                    │
│          │                                                        │
│          ▼                                                        │
│  KeyboardView.generateReply()                                    │
│  - Sets isGenerating = true                                      │
│  - Clears errorMessage                                           │
│          │                                                        │
│          ▼                                                        │
│  OpenAIService.generateReply(for:)                               │
│  - Checks consent                                                │
│  - Calls generateReplyViaBackend()                               │
│          │                                                        │
│          ▼                                                        │
│  generateReplyViaBackend() Makes HTTP POST Request               │
│  - URL: https://backend.api/generate-reply                       │
│  - Headers: Authorization: Bearer {token}                        │
│  - Body: { comment, deviceId, language, settings }              │
│          │                                                        │
└────────────────────────────────────────────────────────────────────┘
                             │
                             ▼
┌────────────────────────────────────────────────────────────────────┐
│ BACKEND API                                                        │
│                                                                    │
│ Processes Request                                                 │
│ - Checks user's credit balance                                   │
│          │                                                        │
│          ▼ (User has 0 credits)                                  │
│ Returns 402 Payment Required                                     │
│ {                                                                │
│   "error": "insufficient_credits",                              │
│   "message": "You have 0 credits remaining...",                │
│   "retryAfter": null                                            │
│ }                                                                │
│          │                                                        │
└────────────────────────────────────────────────────────────────────┘
                             │
                             ▼
┌────────────────────────────────────────────────────────────────────┐
│ OPENAISERVICE - ERROR HANDLING                                    │
│                                                                    │
│ generateReplyViaBackend() receives response                       │
│          │                                                        │
│          ▼                                                        │
│ switch httpResponse.statusCode:                                 │
│    case 402:                                                     │
│       - Decode BackendErrorResponse from response data         │
│       - Call mapBackendError(errorResponse)                    │
│          │                                                        │
│          ▼                                                        │
│ mapBackendError() function                                      │
│ {                                                                │
│   let errorCode = "insufficient_credits"                        │
│   switch errorCode {                                            │
│     case "insufficient_credits":                               │
│       return InstaReplyError.insufficientCredits(               │
│         message: "You have 0 credits..."                       │
│       )                                                         │
│   }                                                              │
│ }                                                                │
│          │                                                        │
│          ▼                                                        │
│ Throw InstaReplyError.insufficientCredits                       │
│          │                                                        │
└────────────────────────────────────────────────────────────────────┘
                             │
                             ▼
┌────────────────────────────────────────────────────────────────────┐
│ KEYBOARD EXTENSION - ERROR CAUGHT                                 │
│                                                                    │
│ generateReply() catch block:                                      │
│   catch {                                                        │
│     await MainActor.run {                                       │
│       errorMessage = error.localizedDescription                │
│       isGenerating = false                                      │
│     }                                                            │
│   }                                                              │
│          │                                                        │
│          ▼                                                        │
│ @State var errorMessage is updated with:                        │
│ "You have 0 credits remaining. Free credits reset at           │
│  midnight UTC."                                                 │
│          │                                                        │
│          ▼                                                        │
│ SwiftUI Re-renders with error message                           │
│          │                                                        │
│          ▼                                                        │
│ if let error = errorMessage { ... }                             │
│   Shows red error banner with icon and message                  │
│          │                                                        │
│          ▼                                                        │
│  ┌────────────────────────────────────────┐                     │
│  │ ⚠️ You have 0 credits remaining.      │                     │
│  │    Free credits reset at midnight UTC. │                     │
│  └────────────────────────────────────────┘                     │
│         (Red background, warning icon)                          │
│                                                                    │
└────────────────────────────────────────────────────────────────────┘
```

---

## 2. Error Type Mapping

```
┌──────────────────────────────────────────────┐
│ BackendErrorResponse                         │
│ ┌────────────────────────────────────────┐   │
│ │ error: "insufficient_credits"          │   │
│ │ message: "You have 0 credits..."       │   │
│ │ retryAfter: null                       │   │
│ └────────────────────────────────────────┘   │
└──────────────────────────────────────────────┘
                       │
                       ▼
        ┌──────────────────────────┐
        │  mapBackendError()        │
        │  Converts to              │
        │  InstaReplyError case     │
        └──────────────────────────┘
                       │
                       ▼
┌──────────────────────────────────────────────────────────┐
│ InstaReplyError.insufficientCredits(message: String?)   │
│                                                         │
│ var errorDescription: String? {                        │
│   return message ?? "You have 0 credits..."           │
│ }                                                      │
│                                                         │
│ var recoverySuggestion: String? {                      │
│   return "Open the main app to purchase credits..."   │
│ }                                                      │
└──────────────────────────────────────────────────────────┘
                       │
                       ▼
              error.localizedDescription
                       │
                       ▼
        Displayed in Keyboard Red Banner
```

---

## 3. State Management Flow

```
KeyboardView State:

┌────────────────────────────────────────────┐
│ @State private var commentText = ""        │  User input
├────────────────────────────────────────────┤
│ @State private var isGenerating = false    │  Loading state
├────────────────────────────────────────────┤
│ @State private var errorMessage: String?   │  Error display
├────────────────────────────────────────────┤
│ @State private var showSuccess = false     │  Success toast
└────────────────────────────────────────────┘

Flow on 402 Error:

[Initial]  →  [Generating]  →  [Error]  →  [Reset]
  │              │              │           │
  │              │              │           │
commentText    errorMessage   errorMessage ← nil
≠ ""           = nil          ≠ nil        showSuccess=false
               isGenerating   isGenerating ← false
               = true         = false

```

---

## 4. UI Component Hierarchy

```
KeyboardView
├── HStack (Top Bar)
│   ├── Text("Instarep.ly")
│   └── Button(switch keyboard)
│
├── Divider
│
└── MainKeyboardView
    ├── VStack (Comment Input)
    │   ├── HStack (Label + Clear)
    │   ├── TextEditor (comment input)
    │   └── Button (Paste)
    │
    ├── HStack (Action Buttons)
    │   ├── Button (Generate) ← Calls generateReply()
    │   └── Button (Clear)
    │
    ├── IF showSuccess
    │   └── Success Banner (Green)
    │
    ├── IF let errorMessage
    │   └── ERROR BANNER (RED) ◄─── Shows 402 error here
    │       ├── Image (⚠️)
    │       └── Text (error message)
    │
    └── Spacer

ERROR BANNER DETAILS:
┌─────────────────────────────────────┐
│ HStack(alignment: .top)              │
│ ├── Image("exclamationmark.tri...") │
│ │   .foregroundColor(.red)           │
│ └── Text(errorMessage)              │
│     .font(.caption)                 │
│     .foregroundColor(.red)          │
│     .fixedSize(...)                 │
│                                     │
│ Styling:                            │
│ - Background: Color.red.opacity(0.1)│
│ - Padding: 8px                      │
│ - BorderRadius: 8px                 │
│ - Frame: maxWidth .infinity         │
└─────────────────────────────────────┘
```

---

## 5. Data Model Relationships

```
HTTPResponse (402 Payment Required)
          │
          ▼
    JSONDecoder
          │
          ▼
BackendErrorResponse ────┐
  ├── error: String      │
  ├── message: String?   │
  └── retryAfter: Int?   │
                         │
                         ▼
              mapBackendError()
                         │
                         ▼
          InstaReplyError
          ├── case insufficientCredits(message: String?)
          ├── errorDescription → String
          └── recoverySuggestion → String
                         │
                         ▼
              error.localizedDescription
                         │
                         ▼
            errorMessage @State variable
                         │
                         ▼
              Red Error Banner in UI
```

---

## 6. Error Message Display Logic

```
MainKeyboardView.body:

VStack {
    // ... other UI elements ...
    
    if showSuccess {
        // Green success banner
    }
    
    if let error = errorMessage {  ◄─── THIS IS WHERE ERROR IS SHOWN
        HStack(alignment: .top) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundColor(.red)
            
            Text(error)
                .font(.caption)
                .foregroundColor(.red)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 8)
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity)
        .background(Color.red.opacity(0.1))
        .cornerRadius(8)
        .padding(.horizontal, 12)
    }
    
    Spacer(minLength: 8)
}

MessageContent:
┌───────────────────────────────────┐
│ ⚠️  You have 0 credits remaining. │
│     Free credits reset at          │
│     midnight UTC.                  │
└───────────────────────────────────┘
  Light red background, red text
```

---

## 7. Complete Error Lifecycle Timeline

```
t=0s    User starts typing
        errorMessage = nil
        showSuccess = false

t=1s    User taps "Generate Reply"
        errorMessage = nil (cleared)
        showSuccess = false
        isGenerating = true ◄─── UI shows "Generating..."

t=1.5s  OpenAIService.generateReply() called
        Makes HTTP request to backend API

t=2.5s  Backend processes request
        Checks credit balance
        Credits available = 0

t=3s    Backend returns HTTP 402
        {
          "error": "insufficient_credits",
          "message": "You have 0 credits remaining..."
        }

t=3.1s  APIClient receives 402 response
        Calls JSONDecoder on response body

t=3.2s  OpenAIService receives 402 status code
        case 402: {
          Decodes BackendErrorResponse
          Calls mapBackendError()
          Throws InstaReplyError.insufficientCredits()
        }

t=3.3s  generateReply() throws error
        Error propagates up to generateReply() caller

t=3.4s  generateReply() catch block catches error
        errorMessage = error.localizedDescription
        "You have 0 credits remaining. Free credits..."
        isGenerating = false

t=3.5s  SwiftUI detects @State change
        Re-renders MainKeyboardView

t=3.6s  Red error banner appears on screen
        "⚠️  You have 0 credits remaining..."

t=3.7s  User reads error message
        Understands they need to purchase credits or wait

t=3.8s  User takes action:
        - Tap comment to clear error
        - Open main app to purchase credits
        - Wait for free credits to reset at midnight
```

---

## 8. Key Code Locations Quick Reference

```
File: OpenAIService.swift
├── Line 169-175    ← 402 Status Code Handling
├── Line 31-66      ← mapBackendError() Function
└── Line 101-214    ← generateReplyViaBackend() Method

File: Models.swift
├── Line 262-266    ← BackendErrorResponse Definition
├── Line 434-445    ← InstaReplyError Definition
└── Line 464-475    ← insufficientCredits Error Case

File: KeyboardView.swift
├── Line 14-17      ← @State Variables
├── Line 184-199    ← Error Display UI
├── Line 211-242    ← generateReply() Function
└── Line 237-240    ← Error Catch Block

File: ContentView.swift
├── Line 209-228    ← generateTestReply() in Main App
├── Line 135-142    ← Error Display (Main App)
├── Line 366-384    ← Buy Credits Button
└── Line 475-485    ← PaywallView Integration
```

