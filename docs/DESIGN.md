# Kosh — Design Guide

Simple design rules for the Kosh iOS banking app. Follow these for every screen.

---

## 1. Brand

- **Name:** Kosh (कोष — "treasury")
- **Feel:** trustworthy, calm, premium, modern
- **Style:** clean and minimal, lots of white space, numbers easy to read
- **Platform:** iPhone, Apple Human Interface Guidelines, light mode first (dark mode later)

---

## 2. Colours

### Brand gradient
Diagonal, top-left → bottom-right:

`#1E1B4B` (deep indigo) → `#3730A3` (royal blue) → `#0D9488` (teal)

Use the gradient **only** on:
- Main account balance card
- Primary buttons
- Lock screen background

### Base colours

| Name | Hex | Use |
| --- | --- | --- |
| Background | `#F8FAFC` | Screen background |
| Card | `#FFFFFF` | Cards and lists |
| Text primary | `#0F172A` | Titles, amounts |
| Text secondary | `#64748B` | Labels, dates, hints |
| Divider | `#E2E8F0` | Lines between rows |

### Meaning colours

| Name | Hex | Use |
| --- | --- | --- |
| Success / money in | `#16A34A` | Credits (+₹), success states |
| Money out | `#0F172A` | Debits (normal, so not red) |
| Error | `#DC2626` | Errors, sign out, destructive actions |
| Warning | `#D97706` | Limits, cooling-off notices |
| AI accent | `#8B5CF6` | Assistant, insights, sparkle icon |

---

## 3. Typography

Font: **SF Pro** (system font). Support Dynamic Type.

| Style | Size / weight | Use |
| --- | --- | --- |
| Balance | 34 / Bold, tabular digits | Main balance |
| Title | 28 / Bold | Screen titles |
| Headline | 17 / Semibold | Card titles, section headers |
| Body | 17 / Regular | Normal text |
| Subhead | 15 / Regular | List row details |
| Caption | 12 / Regular | Dates, small labels |

**Money format:** `₹ 1,24,560.00` (Indian grouping). The ₹ symbol and paise are slightly smaller than the main amount.

---

## 4. Spacing & shape

- Spacing scale: **4, 8, 12, 16, 24, 32**
- Screen side padding: **16**
- Card corner radius: **20**; buttons: **14**; chips: fully round
- Card shadow: y 4, blur 16, black at 6%
- Minimum tap target: **44 × 44**

---

## 5. Icons

- SF Symbols, line style, regular weight
- Key icons: `house`, `list.bullet.rectangle`, `arrow.left.arrow.right`, `chart.pie`, `person.crop.circle`, `faceid`, `lock.fill`, `eye` / `eye.slash`, `sparkles`

---

## 6. Components

| Component | Rules |
| --- | --- |
| **Balance card** | Gradient background, white text, account name, masked number (•••• 4821), balance, eye toggle |
| **Account card** | White card, account type, masked number, balance |
| **Primary button** | Gradient fill, white text, full width, 52 tall |
| **Secondary button** | White with 1pt `#E2E8F0` border, primary text |
| **Quick action** | 56pt circle icon + label below (Send, Request, Pay bills, Scan QR) |
| **Transaction row** | Merchant initial/logo, name, category + date, amount on the right |
| **Info banner** | Rounded, light tint of meaning colour + icon (e.g. amber for limits) |
| **AI card** | White card, violet sparkle, label "Generated on device · Private" |
| **Tab bar** | Home, Transactions, Transfer (centre, highlighted), Insights, Profile |

---

## 7. Screens

1. **Lock** — gradient background, logo, "Welcome back", Face ID button, "Use passcode" link
2. **Home** — greeting, account card carousel, quick actions, "Ask Kosh" bar, recent transactions
3. **Account detail** — gradient header card, filters (All / In / Out), search, transactions by date
4. **Transfer** — choose payee → enter amount → review → Face ID confirm → success
5. **Insights** — month picker, spending donut chart, AI summary card, top merchants
6. **Assistant** — chat with text + rich cards, "Steps" line, transfer draft card with Face ID button
7. **Profile & security** — Face ID toggle, trusted devices, session timeout, hide balances, sign out

---

## 8. Banking design rules

1. **Balances first.** The amount is the biggest thing on the screen.
2. **Hide what's private.** Eye toggle on balances; card and account numbers masked.
3. **Always confirm money.** Every transfer has a review screen (to, from, amount, fee, total) and Face ID.
4. **Show trust.** Lock icon and "Secured by Face ID" on sensitive screens.
5. **Plain language.** Short, calm, no jargon. Say what happened and what to do next.
6. **No dark patterns.** No hidden fees, no tricky buttons, cancel is always easy to find.
7. **Accessible.** WCAG AA contrast (including text on the gradient), Dynamic Type, VoiceOver labels on every amount.
8. **Protect the screen.** Balances hidden in the app switcher and during screen recording.

---

## 9. Words to use

| Instead of | Say |
| --- | --- |
| "Transaction failed (Error 502)" | "We couldn't send the money. Nothing was deducted. Try again." |
| "Authenticate" | "Confirm with Face ID" |
| "Beneficiary" | "Payee" |
| "Insufficient funds" | "Not enough balance in this account" |
