# RevenueCat Premium Tier Integration Guide

This guide walks you through implementing premium subscriptions using RevenueCat, including App Store Connect setup, backend webhooks, and iOS integration.

## Why RevenueCat?

- **Unified API**: Works with Apple App Store and Google Play
- **Webhook events**: Real-time subscription status updates
- **No server management**: Hosted infrastructure
- **Trial management**: Built-in free trial support
- **Revenue analytics**: Charts and metrics
- **Customer support tools**: Refunds, cancellations, etc.

## Table of Contents

1. [Prerequisites](#prerequisites)
2. [App Store Connect Setup](#app-store-connect-setup)
3. [RevenueCat Account Setup](#revenuecat-account-setup)
4. [Define Subscription Products](#define-subscription-products)
5. [Backend Webhook Integration](#backend-webhook-integration)
6. [iOS App Integration](#ios-app-integration)
7. [Testing](#testing)
8. [Production Checklist](#production-checklist)

---

## Prerequisites

- Apple Developer Account ($99/year enrollment)
- Completed [Supabase Database Setup](./SUPABASE_DATABASE_SETUP.md)
- iOS app ready for in-app purchases
- Backend deployed on Vercel

---

## App Store Connect Setup

### Step 1: Agreements & Banking

1. Go to [App Store Connect](https://appstoreconnect.apple.com)
2. Navigate to "Agreements, Tax, and Banking"
3. Complete:
   - **Paid Applications Agreement**
   - **Tax Information**
   - **Banking Information** (for receiving payments)
4. Wait for approval (~1-2 days)

### Step 2: Create App

1. Go to "My Apps" → "+"
2. Select "New App"
3. Fill in:
   - **Platform**: iOS
   - **Name**: "Instarep.ly"
   - **Primary Language**: English
   - **Bundle ID**: Select `com.bontecou.InstaReply`
   - **SKU**: `instarep-ly-ios` (unique identifier)
4. Create

### Step 3: Create Subscription Group

1. In your app, go to "Features" → "In-App Purchases"
2. Click "+" → "Auto-Renewable Subscription"
3. Click "Create Subscription Group"
4. **Reference Name**: "Instarep.ly Premium"
5. Create

### Step 4: Create Subscription Products

Create two subscription tiers:

#### Product 1: Monthly Premium

1. Click "+" in subscription group
2. Fill in:
   - **Reference Name**: "Premium Monthly"
   - **Product ID**: `com.bontecou.InstaReply.premium.monthly`
   - **Subscription Duration**: 1 Month
3. Add pricing:
   - **Price**: $4.99 USD (adjust as needed)
4. Add localizations:
   - **Display Name**: "Premium Monthly"
   - **Description**: "1000 AI-generated replies per month"
5. Add free trial (optional):
   - **Trial Duration**: 7 Days
6. Save

#### Product 2: Yearly Premium

1. Click "+" in subscription group
2. Fill in:
   - **Reference Name**: "Premium Yearly"
   - **Product ID**: `com.bontecou.InstaReply.premium.yearly`
   - **Subscription Duration**: 1 Year
3. Add pricing:
   - **Price**: $49.99 USD (~$4.17/month, 17% discount)
4. Add localizations:
   - **Display Name**: "Premium Yearly"
   - **Description**: "1000 AI-generated replies per month, billed annually"
5. Add free trial (optional):
   - **Trial Duration**: 7 Days
6. Save

### Step 5: Submit for Review

1. Click "Submit for Review" on each product
2. Add screenshot (from iOS app showing subscription)
3. Add review notes if needed
4. Submit

Note: Products must be approved before testing with TestFlight or production.

---

## RevenueCat Account Setup

### Step 1: Create Account

1. Go to [RevenueCat](https://www.revenuecat.com)
2. Sign up (free tier available)
3. Create new project: "Instarep.ly"

### Step 2: Configure App

1. Click "Add App"
2. Fill in:
   - **App Name**: "Instarep.ly iOS"
   - **Platform**: Apple App Store
   - **Bundle ID**: `com.bontecou.InstaReply`
3. Create

### Step 3: Add App Store Connect API Key

1. Go to App Store Connect → Users and Access → Keys → App Store Connect API
2. Click "+" to create new key
3. Fill in:
   - **Name**: "RevenueCat"
   - **Access**: Admin or App Manager
4. Download `.p8` key file (only downloadable once!)
5. Note **Issuer ID** and **Key ID**

In RevenueCat:
1. Go to Project Settings → App → Apple App Store
2. Upload App Store Connect API Key:
   - **Issuer ID**: From App Store Connect
   - **Key ID**: From App Store Connect
   - **Private Key**: Upload `.p8` file
3. Save

### Step 4: Create Entitlements

1. Go to RevenueCat Dashboard → Entitlements
2. Click "New Entitlement"
3. Fill in:
   - **Identifier**: `premium`
   - **Display Name**: "Premium Access"
4. Create

### Step 5: Create Products

1. Go to RevenueCat Dashboard → Products
2. Click "Import from App Store" (if connected)
3. Or manually add:
   - **Identifier**: `premium_monthly`
   - **Product ID**: `com.bontecou.InstaReply.premium.monthly`
   - **Type**: Subscription
   - **Attach to Entitlement**: `premium`
4. Repeat for yearly product

### Step 6: Create Offering

1. Go to RevenueCat Dashboard → Offerings
2. Click "New Offering"
3. Fill in:
   - **Identifier**: `default`
   - **Description**: "Default Offering"
4. Add packages:
   - **Monthly**: `premium_monthly`
   - **Annual**: `premium_yearly`
5. Set as **Current Offering**

### Step 7: Get API Keys

1. Go to Project Settings → API Keys
2. Copy:
   - **Public SDK Key** (for iOS app)
   - **Secret Key** (for backend webhooks)

---

## Define Subscription Products

In your backend, create: `backend/lib/subscription-tiers.ts`

```typescript
export interface SubscriptionTier {
  id: 'free' | 'premium';
  name: string;
  monthlyLimit: number;
  price?: {
    monthly: number;
    yearly: number;
  };
  features: string[];
}

export const SUBSCRIPTION_TIERS: Record<string, SubscriptionTier> = {
  free: {
    id: 'free',
    name: 'Free',
    monthlyLimit: 50,
    features: [
      '50 AI-generated replies per month',
      'Basic tones and styles',
      'Standard support',
    ],
  },
  premium: {
    id: 'premium',
    name: 'Premium',
    monthlyLimit: 1000,
    price: {
      monthly: 4.99,
      yearly: 49.99,
    },
    features: [
      '1,000 AI-generated replies per month',
      'All tones and styles',
      'Custom prompts',
      'Priority support',
      'Early access to new features',
    ],
  },
};

export function getTierLimit(tier: 'free' | 'premium'): number {
  return SUBSCRIPTION_TIERS[tier].monthlyLimit;
}
```

---

## Backend Webhook Integration

### Step 1: Create Webhook Endpoint

Create: `backend/api/webhooks/revenuecat.ts`

```typescript
import { VercelRequest, VercelResponse } from '@vercel/node';
import crypto from 'crypto';
import { supabase } from '../../lib/supabase';

const REVENUECAT_WEBHOOK_SECRET = process.env.REVENUECAT_WEBHOOK_SECRET!;

interface RevenueCatWebhook {
  event: {
    type: string;
    app_user_id: string;
    product_id: string;
    entitlement_ids: string[];
    purchased_at_ms: number;
    expiration_at_ms: number | null;
    store: string;
  };
}

export default async function handler(req: VercelRequest, res: VercelResponse) {
  if (req.method !== 'POST') {
    return res.status(405).json({ error: 'Method not allowed' });
  }

  try {
    // Verify webhook signature
    const signature = req.headers['x-revenuecat-signature'] as string;
    const isValid = verifyWebhookSignature(
      JSON.stringify(req.body),
      signature,
      REVENUECAT_WEBHOOK_SECRET
    );

    if (!isValid) {
      console.error('Invalid webhook signature');
      return res.status(401).json({ error: 'Invalid signature' });
    }

    const webhook = req.body as RevenueCatWebhook;
    const userId = webhook.event.app_user_id;

    console.log(`Webhook received: ${webhook.event.type} for user ${userId}`);

    // Handle different event types
    switch (webhook.event.type) {
      case 'INITIAL_PURCHASE':
      case 'RENEWAL':
      case 'PRODUCT_CHANGE':
        await handleSubscriptionActive(webhook);
        break;

      case 'CANCELLATION':
      case 'EXPIRATION':
      case 'BILLING_ISSUE':
        await handleSubscriptionInactive(webhook);
        break;

      case 'UNCANCELLATION':
        await handleSubscriptionActive(webhook);
        break;

      default:
        console.log(`Unhandled event type: ${webhook.event.type}`);
    }

    return res.status(200).json({ received: true });
  } catch (error) {
    console.error('Webhook error:', error);
    return res.status(500).json({ error: 'Internal server error' });
  }
}

function verifyWebhookSignature(
  payload: string,
  signature: string,
  secret: string
): boolean {
  const hmac = crypto.createHmac('sha256', secret);
  const expectedSignature = hmac.update(payload).digest('hex');
  return signature === expectedSignature;
}

async function handleSubscriptionActive(webhook: RevenueCatWebhook) {
  const userId = webhook.event.app_user_id;
  const expiresAt = webhook.event.expiration_at_ms
    ? new Date(webhook.event.expiration_at_ms).toISOString()
    : null;

  // Determine tier based on entitlements
  const tier = webhook.event.entitlement_ids.includes('premium') ? 'premium' : 'free';

  // Update user in database
  const { error } = await supabase
    .from('users')
    .update({
      tier,
      subscription_status: 'active',
      subscription_expires_at: expiresAt,
    })
    .eq('id', userId);

  if (error) {
    console.error(`Error updating user ${userId}:`, error);
    throw error;
  }

  console.log(`User ${userId} upgraded to ${tier}`);
}

async function handleSubscriptionInactive(webhook: RevenueCatWebhook) {
  const userId = webhook.event.app_user_id;

  // Downgrade to free tier
  const { error } = await supabase
    .from('users')
    .update({
      tier: 'free',
      subscription_status: 'inactive',
      subscription_expires_at: null,
    })
    .eq('id', userId);

  if (error) {
    console.error(`Error updating user ${userId}:`, error);
    throw error;
  }

  console.log(`User ${userId} downgraded to free`);
}
```

### Step 2: Configure Webhook in RevenueCat

1. Go to RevenueCat Dashboard → Integrations → Webhooks
2. Click "Add Webhook"
3. Fill in:
   - **URL**: `https://your-backend.vercel.app/api/webhooks/revenuecat`
   - **Authorization Header**: Leave blank (using signature)
4. Generate webhook secret → Copy it
5. Add to Vercel environment variables:

```bash
vercel env add REVENUECAT_WEBHOOK_SECRET
# Paste the webhook secret
```

### Step 3: Test Webhook

1. In RevenueCat Dashboard → Webhooks
2. Click "Send Test Event"
3. Check your backend logs in Vercel

---

## iOS App Integration

### Step 1: Install RevenueCat SDK

Using Swift Package Manager:

1. In Xcode, go to File → Add Packages
2. Enter URL: `https://github.com/RevenueCat/purchases-ios`
3. Select version: 4.x.x
4. Add to target

Or using CocoaPods:

```ruby
pod 'RevenueCat', '~> 4.0'
```

### Step 2: Configure SDK

Update: `InstaReply/InstaReply/InstaReplyApp.swift`

```swift
import SwiftUI
import RevenueCat

@main
struct InstaReplyApp: App {
    init() {
        // Configure RevenueCat
        Purchases.logLevel = .debug
        Purchases.configure(withAPIKey: "your_revenuecat_public_key")
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
        }
    }
}
```

### Step 3: Create Subscription Service

Create: `InstaReply/Shared/SubscriptionService.swift`

```swift
import Foundation
import RevenueCat

class SubscriptionService: ObservableObject {
    static let shared = SubscriptionService()

    @Published var offerings: Offerings?
    @Published var currentTier: SubscriptionTier = .free
    @Published var isLoading = false

    enum SubscriptionTier {
        case free
        case premium

        var displayName: String {
            switch self {
            case .free: return "Free"
            case .premium: return "Premium"
            }
        }
    }

    private init() {
        fetchOfferings()
        checkSubscriptionStatus()
    }

    // MARK: - Fetch Offerings

    func fetchOfferings() {
        isLoading = true

        Purchases.shared.getOfferings { offerings, error in
            DispatchQueue.main.async {
                self.isLoading = false

                if let error = error {
                    print("Error fetching offerings: \(error)")
                    return
                }

                self.offerings = offerings
            }
        }
    }

    // MARK: - Check Subscription Status

    func checkSubscriptionStatus() {
        Purchases.shared.getCustomerInfo { customerInfo, error in
            if let error = error {
                print("Error getting customer info: \(error)")
                return
            }

            DispatchQueue.main.async {
                if customerInfo?.entitlements["premium"]?.isActive == true {
                    self.currentTier = .premium
                } else {
                    self.currentTier = .free
                }
            }
        }
    }

    // MARK: - Purchase

    func purchase(package: Package, completion: @escaping (Result<CustomerInfo, Error>) -> Void) {
        isLoading = true

        Purchases.shared.purchase(package: package) { transaction, customerInfo, error, userCancelled in
            DispatchQueue.main.async {
                self.isLoading = false

                if userCancelled {
                    completion(.failure(NSError(domain: "UserCancelled", code: 0)))
                    return
                }

                if let error = error {
                    completion(.failure(error))
                    return
                }

                if let customerInfo = customerInfo {
                    // Update tier
                    if customerInfo.entitlements["premium"]?.isActive == true {
                        self.currentTier = .premium
                    }

                    completion(.success(customerInfo))
                }
            }
        }
    }

    // MARK: - Restore Purchases

    func restorePurchases(completion: @escaping (Result<CustomerInfo, Error>) -> Void) {
        isLoading = true

        Purchases.shared.restorePurchases { customerInfo, error in
            DispatchQueue.main.async {
                self.isLoading = false

                if let error = error {
                    completion(.failure(error))
                    return
                }

                if let customerInfo = customerInfo {
                    // Update tier
                    if customerInfo.entitlements["premium"]?.isActive == true {
                        self.currentTier = .premium
                    } else {
                        self.currentTier = .free
                    }

                    completion(.success(customerInfo))
                }
            }
        }
    }

    // MARK: - Check Entitlement

    func hasPremiumAccess() -> Bool {
        return currentTier == .premium
    }
}
```

### Step 4: Create Paywall View

Create: `InstaReply/InstaReply/PaywallView.swift`

```swift
import SwiftUI
import RevenueCat

struct PaywallView: View {
    @Environment(\.dismiss) private var dismiss
    @StateObject private var subscriptionService = SubscriptionService.shared

    @State private var selectedPackage: Package?
    @State private var isLoading = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationView {
            ScrollView {
                VStack(spacing: 24) {
                    // Header
                    VStack(spacing: 8) {
                        Image(systemName: "crown.fill")
                            .font(.system(size: 60))
                            .foregroundColor(.yellow)

                        Text("Upgrade to Premium")
                            .font(.title)
                            .fontWeight(.bold)

                        Text("Unlock unlimited AI-generated replies")
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                    }
                    .padding(.top, 32)

                    // Features
                    VStack(alignment: .leading, spacing: 16) {
                        FeatureRow(icon: "sparkles", title: "1,000 replies per month", description: "20x more than free tier")
                        FeatureRow(icon: "paintbrush", title: "All tones & styles", description: "Professional, casual, witty, and more")
                        FeatureRow(icon: "wand.and.stars", title: "Custom prompts", description: "Fine-tune AI to match your voice")
                        FeatureRow(icon: "person.fill.checkmark", title: "Priority support", description: "Get help when you need it")
                    }
                    .padding()

                    // Subscription options
                    if let offering = subscriptionService.offerings?.current {
                        VStack(spacing: 12) {
                            ForEach(offering.availablePackages, id: \.identifier) { package in
                                PackageCard(
                                    package: package,
                                    isSelected: selectedPackage?.identifier == package.identifier
                                ) {
                                    selectedPackage = package
                                }
                            }
                        }
                        .padding(.horizontal)
                    }

                    // Subscribe button
                    Button(action: handlePurchase) {
                        HStack {
                            if isLoading {
                                ProgressView()
                                    .progressViewStyle(CircularProgressViewStyle(tint: .white))
                            } else {
                                Text("Start Free Trial")
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .frame(height: 56)
                        .background(Color.blue)
                        .foregroundColor(.white)
                        .cornerRadius(12)
                    }
                    .padding(.horizontal, 32)
                    .disabled(selectedPackage == nil || isLoading)

                    if let error = errorMessage {
                        Text(error)
                            .font(.caption)
                            .foregroundColor(.red)
                            .padding(.horizontal)
                    }

                    // Restore purchases
                    Button("Restore Purchases") {
                        handleRestore()
                    }
                    .font(.caption)
                    .foregroundColor(.secondary)

                    // Terms
                    VStack(spacing: 4) {
                        Text("7-day free trial, then \(selectedPackage?.localizedPriceString ?? "$4.99")/month")
                            .font(.caption2)
                        Text("Cancel anytime in Settings")
                            .font(.caption2)
                        Text("Terms • Privacy")
                            .font(.caption2)
                    }
                    .foregroundColor(.secondary)
                    .padding(.bottom, 32)
                }
            }
            .navigationBarItems(trailing: Button("Close") { dismiss() })
        }
        .onAppear {
            // Select first package by default
            selectedPackage = subscriptionService.offerings?.current?.availablePackages.first
        }
    }

    private func handlePurchase() {
        guard let package = selectedPackage else { return }

        isLoading = true
        errorMessage = nil

        subscriptionService.purchase(package: package) { result in
            isLoading = false

            switch result {
            case .success:
                dismiss()
            case .failure(let error):
                errorMessage = error.localizedDescription
            }
        }
    }

    private func handleRestore() {
        isLoading = true
        errorMessage = nil

        subscriptionService.restorePurchases { result in
            isLoading = false

            switch result {
            case .success:
                if subscriptionService.hasPremiumAccess() {
                    dismiss()
                } else {
                    errorMessage = "No active subscriptions found"
                }
            case .failure(let error):
                errorMessage = error.localizedDescription
            }
        }
    }
}

struct FeatureRow: View {
    let icon: String
    let title: String
    let description: String

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.title2)
                .foregroundColor(.blue)
                .frame(width: 32)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.subheadline)
                    .fontWeight(.semibold)
                Text(description)
                    .font(.caption)
                    .foregroundColor(.secondary)
            }

            Spacer()
        }
    }
}

struct PackageCard: View {
    let package: Package
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text(package.storeProduct.localizedTitle)
                        .font(.headline)
                    Text(package.storeProduct.localizedDescription)
                        .font(.caption)
                        .foregroundColor(.secondary)
                }

                Spacer()

                Text(package.localizedPriceString)
                    .font(.headline)
                    .foregroundColor(.blue)
            }
            .padding()
            .background(isSelected ? Color.blue.opacity(0.1) : Color(.systemGray6))
            .cornerRadius(12)
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .stroke(isSelected ? Color.blue : Color.clear, lineWidth: 2)
            )
        }
        .buttonStyle(PlainButtonStyle())
    }
}
```

### Step 5: Add Paywall Trigger

Update: `InstaReply/InstaReply/ContentView.swift`

```swift
struct ContentView: View {
    @State private var showPaywall = false
    @StateObject private var subscriptionService = SubscriptionService.shared

    // ... existing code ...

    var body: some View {
        // ... existing code ...
        .sheet(isPresented: $showPaywall) {
            PaywallView()
        }
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                if subscriptionService.currentTier == .free {
                    Button("Upgrade") {
                        showPaywall = true
                    }
                    .foregroundColor(.blue)
                }
            }
        }
    }
}
```

### Step 6: Set User ID

When user signs in, set RevenueCat user ID:

```swift
// In AuthService after successful authentication
Purchases.shared.logIn(userId) { customerInfo, created, error in
    if let error = error {
        print("Error logging in to RevenueCat: \(error)")
        return
    }

    print("RevenueCat user logged in: \(userId)")
}
```

---

## Testing

### Step 1: Create Sandbox Tester

1. Go to App Store Connect → Users and Access → Sandbox Testers
2. Click "+"
3. Create test account with unique email
4. Save credentials

### Step 2: Test in Simulator/Device

1. Sign out of App Store (Settings → App Store → Sign Out)
2. Run app in Xcode
3. Navigate to paywall
4. Select subscription
5. Click "Subscribe"
6. Sign in with sandbox tester account
7. Confirm purchase
8. Verify subscription activates

### Step 3: Verify Webhook

1. Check Vercel logs for webhook event
2. Verify user tier updated in Supabase
3. Verify app shows premium features

---

## Production Checklist

Before launching:

- [ ] Complete App Store Connect banking/tax setup
- [ ] Subscription products approved in App Store
- [ ] RevenueCat webhook configured and tested
- [ ] Sandbox testing completed
- [ ] Privacy policy includes subscription info
- [ ] Terms of service includes refund policy
- [ ] App review submission includes subscription screenshot
- [ ] Support email configured in App Store Connect
- [ ] Monitoring set up for webhook failures
- [ ] Analytics tracking for conversion rates

---

## Resources

- [RevenueCat Documentation](https://www.revenuecat.com/docs)
- [App Store Subscriptions Guide](https://developer.apple.com/app-store/subscriptions/)
- [RevenueCat iOS SDK](https://github.com/RevenueCat/purchases-ios)
- [Testing Subscriptions](https://www.revenuecat.com/docs/test-and-launch/testing)

---

## Next Steps

✅ **RevenueCat integration complete!**

You now have:
- Premium subscription tiers
- Automated webhook updates
- Beautiful paywall UI
- Free trial support

**Additional features to consider:**
- Promotional offers (50% off first month)
- Referral program
- Family sharing
- Lifetime unlock option
