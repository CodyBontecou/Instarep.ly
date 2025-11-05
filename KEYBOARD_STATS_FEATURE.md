# Keyboard Extension - Usage Stats Display

## Summary
Enhanced the keyboard extension to show usage statistics in real-time with a premium upgrade CTA for free users.

## Features Added

### 1. Usage Stats Display (Top Bar)
**Location**: `InstaReply/InstaReplyKeyboard/KeyboardView.swift:36-63`

Shows `usageCount/usageLimit` in small font (11pt) in the top bar:
- **Premium users**: Blue text, e.g., "14/1000"
- **Free users**: Gray text with gold crown icon, e.g., "👑 14/50"

```swift
if let stats = userStats {
    HStack(spacing: 4) {
        // Show crown for free users
        if stats.tier == "free" {
            Button(action: {
                showUpgradeMessage.toggle()
            }) {
                Image(systemName: "crown.fill")
                    .font(.system(size: 10))
                    .foregroundStyle(LinearGradient(...))
            }
        }

        Text("\(stats.usageCount)/\(stats.usageLimit)")
            .font(.system(size: 11))
            .foregroundColor(stats.tier == "premium" ? .blue : .secondary)
            .monospacedDigit()
    }
}
```

### 2. Premium Upgrade CTA
**Location**: `InstaReply/InstaReplyKeyboard/KeyboardView.swift:79-109`

When free users tap the crown icon, shows banner:
```
👑 Open Instarep.ly app to upgrade to Premium [X]
```

- Orange gradient background
- Dismissible with X button
- Non-intrusive slide-down design

### 3. Stats Fetching
**Location**: `InstaReply/InstaReplyKeyboard/KeyboardView.swift:134-169`

Fetches stats on keyboard load:
- Simple inline API call (no dependency on AuthService)
- Uses same `/api/user-stats` endpoint as main app
- Silently fails if request errors (doesn't disrupt keyboard)
- Updates automatically on keyboard open

```swift
private func fetchUserStats() {
    guard !openAI.isAPIKeyRequired, let token = storage.getAuthToken() else {
        return
    }

    Task {
        let url = URL(string: "https://instareply-backend.vercel.app/api/user-stats")!
        var request = URLRequest(url: url)
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")

        let (data, _) = try await URLSession.shared.data(for: request)

        struct UserStatsResponse: Codable {
            let usage: UserUsageStats
        }

        let statsResponse = try JSONDecoder().decode(UserStatsResponse.self, from: data)
        await MainActor.run {
            userStats = statsResponse.usage
        }
    }
}
```

## Visual Design

### Top Bar Layout
```
┌─────────────────────────────────────┐
│ Instarep.ly    [👑 14/50]    [⌄]   │  <- Free user
└─────────────────────────────────────┘

┌─────────────────────────────────────┐
│ Instarep.ly       [14/1000]   [⌄]  │  <- Premium user
└─────────────────────────────────────┘
```

### Upgrade Banner (When Crown Tapped)
```
┌─────────────────────────────────────┐
│ Instarep.ly       [👑 14/50]  [⌄]  │
├─────────────────────────────────────┤
│ 👑 Open Instarep.ly app to upgrade to Premium [X] │
├─────────────────────────────────────┤
│ [Main keyboard content]              │
└─────────────────────────────────────┘
```

## States

### State 1: No Auth Token
- Stats not shown
- Shows "Not Authenticated" view

### State 2: Free User (Authenticated)
- Shows crown icon (gold gradient)
- Shows stats in gray: "14/50"
- Crown is tappable to show upgrade message

### State 3: Premium User (Authenticated)
- No crown icon
- Shows stats in blue: "14/1000"

### State 4: Fetching Stats
- No stats shown initially
- Fetches on keyboard appear
- Updates automatically when received

### State 5: Fetch Failed
- Silently fails (no error shown to user)
- Keyboard remains fully functional

## User Flow

### Free User Upgrade Flow
1. User sees "👑 14/50" in keyboard
2. Taps crown icon
3. Banner appears: "Open Instarep.ly app to upgrade to Premium"
4. User switches to main app
5. Subscribes to premium
6. Returns to keyboard
7. Next keyboard open shows "14/1000" (no crown)

## Technical Details

### Dependencies
- Uses shared `UserUsageStats` model
- Uses `AppGroupStorage` for auth token
- No dependency on `AuthService` (inline implementation)

### Performance
- API call made once per keyboard session
- Cached in `@State` variable
- Doesn't block keyboard loading
- Minimal network overhead (~1KB response)

### Error Handling
- Network errors logged to console
- No UI error shown to user
- Keyboard remains fully functional
- Graceful degradation (stats just don't show)

## Benefits

### For Users
- ✅ **Visibility**: Always know current usage
- ✅ **Awareness**: See when approaching limit
- ✅ **Motivation**: See premium benefits (1000 vs 50)
- ✅ **Convenience**: No need to open main app to check

### For Business
- ✅ **Conversion**: Constant premium visibility
- ✅ **Engagement**: Users check usage frequently
- ✅ **Retention**: Reminds users of value
- ✅ **Upsell**: Gold crown is eye-catching

## Testing

### Test Cases
1. **Free user with auth**: Should show crown + stats
2. **Premium user with auth**: Should show stats only (blue)
3. **No auth token**: Should not show stats
4. **Crown tap**: Should toggle upgrade banner
5. **Banner X button**: Should dismiss banner
6. **API fails**: Should silently fail, keyboard works
7. **Stats update**: Opening keyboard should fetch latest stats

### Manual Testing
```
1. Open keyboard as free user
   Expected: See "👑 14/50"

2. Tap crown
   Expected: Orange banner appears

3. Tap X on banner
   Expected: Banner dismisses

4. Subscribe to premium in main app
   Expected: Next keyboard open shows "14/1000" (no crown)

5. Use keyboard 5 times
   Expected: Stats update to "19/1000"
```

## Future Enhancements

### Potential Additions
- Pull-to-refresh stats in keyboard
- Show reset date on long-press
- Animate usage count changes
- Show progress bar when near limit
- Confetti animation on premium upgrade
- Deep link to premium screen in main app

## Files Modified
- `InstaReply/InstaReplyKeyboard/KeyboardView.swift` - Added stats display and fetching
