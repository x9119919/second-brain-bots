# SECOND-BRAIN-BOTS

**5 Grok bots. 1 Postgres brain. Audits every dollar you spend.**

No app. No code. No monthly fee.
Runs on Neon's free Postgres plan + the Grok you already have in X Premium.

| Bot | What it does |
|---|---|
| 1. Subscription Hunter | Reads 12 months of card history, finds every subscription you forgot, flags the ones that went from $9.99 to $13.99 |
| 2. Price Tracker | Logs prices for up to 60 days and tells you when "40% off" is just the normal price with a fake crossed-out tag |
| 3. Bill Negotiator | Reads your phone and internet bills, catches the +5%, drafts the message that asks for the new-customer price |
| 4. Receipt Vault | Remembers every receipt, warranty and return deadline |
| 5. Brain Router | Answers any money question in 1 line: "when does my laptop warranty end?" |

All 5 bots write into the same database, so each one knows what the others found.

---

## How it works

Grok doesn't connect to your bank or your database. It does the hard part in between:

```
your bank CSV / bill / receipt
          │
          ▼
   Grok + bot prompt  ──►  SQL
                            │
                            ▼
                 Neon SQL Editor (Run)
                            │
                            ▼
              the brain does the math (views)
                            │
                            ▼
   paste the result back to Grok  ──►  plain-English answer + next action
```

You paste. Grok writes the SQL. Postgres remembers forever.

---

## Setup — 10 minutes

### 1. Create the brain
1. Sign up at [neon.tech](https://neon.tech) (free plan).
2. Create a project. Any name, any region.
3. Open **SQL Editor**.
4. Paste the whole of [`sql/schema.sql`](sql/schema.sql) and press **Run**.

Done. That one file creates 9 tables and 6 views.

### 2. Optional: try it with fake data first
Run [`sql/demo_data.sql`](sql/demo_data.sql), then:

```sql
SELECT * FROM v_money_leaks;
```

You'll see a forgotten subscription, a 40% price hike, a fake sale, a +5% internet bill and a warranty about to expire.
Remove the demo with [`sql/reset_demo.sql`](sql/reset_demo.sql).

### 3. Set up the 5 bots
Open Grok and start one chat per bot. Paste the prompt from:

| Chat | Prompt |
|---|---|
| Subscription Hunter | [`prompts/01_subscription_hunter.md`](prompts/01_subscription_hunter.md) |
| Price Tracker | [`prompts/02_price_tracker.md`](prompts/02_price_tracker.md) |
| Bill Negotiator | [`prompts/03_bill_negotiator.md`](prompts/03_bill_negotiator.md) |
| Receipt Vault | [`prompts/04_receipt_vault.md`](prompts/04_receipt_vault.md) |
| Brain Router | [`prompts/05_brain_router.md`](prompts/05_brain_router.md) |

Copy everything below the `---` line in each file. The part above it is instructions for you.

### 4. First audit
1. Download 12 months of transactions from your bank or card app as CSV.
2. Paste it into the Subscription Hunter chat.
3. Run the SQL it gives you in Neon.
4. In Neon: `SELECT * FROM v_money_leaks;`
5. Paste the result into the Brain Router chat.

---

## The views (where the math happens)

| View | Answers |
|---|---|
| `v_subscriptions` | What am I paying for every month, and since when? |
| `v_price_hikes` | Which subscriptions got more expensive, and what does it cost me per year? |
| `v_price_verdicts` | Is this sale real? |
| `v_bill_changes` | Which bills went up since last month? |
| `v_deadlines` | What can I still return, and which warranties end soon? |
| `v_money_leaks` | Everything above that needs my attention, biggest first |

---

## Weekly routine — 5 minutes

1. New bills from your inbox → Bill Negotiator
2. New receipts → Receipt Vault
3. Anything you want to buy → Price Tracker
4. `leaks` → Brain Router

Once a month: export the new month of transactions → Subscription Hunter.

Tip: make an email filter that labels every bill and order confirmation. Then the weekly routine is just opening 1 label.

---

## Privacy

- Never store full card, account or Social Security numbers. The prompts strip them, but check before you press Run.
- Use labels like `Visa 4417` for accounts.
- Your Neon database is private to your account. Don't share its connection string.
- Remember that everything you paste into Grok is sent to xAI. Remove anything you don't want to share before pasting.

---

## Honest limits

- **Not automatic.** You paste data in. Grok can't log into your bank or read your inbox on its own.
- **Price tracking needs history.** A verdict needs at least 5 logged prices. The more often you check, the sharper it gets.
- **Subscription detection is pattern-based.** It finds charges that repeat weekly, monthly, quarterly or yearly. A regular coffee shop can look like a subscription: mark it `not a subscription` once and it's gone.
- **Grok can make mistakes.** Read the SQL before you run it. The prompts only ask Grok for INSERTs and SELECTs.
- **This is not financial advice.** It shows you your own numbers. What you do with them is up to you.

---

## Repo structure

```
second-brain-bots/
├── README.md
├── LICENSE
├── sql/
│   ├── schema.sql        ← the brain: run once
│   ├── demo_data.sql     ← optional fake data
│   └── reset_demo.sql    ← removes the fake data
└── prompts/
    ├── 01_subscription_hunter.md
    ├── 02_price_tracker.md
    ├── 03_bill_negotiator.md
    ├── 04_receipt_vault.md
    └── 05_brain_router.md
```

Tested on PostgreSQL 16.

---

**Your bank remembers every charge. Now you do too.**
