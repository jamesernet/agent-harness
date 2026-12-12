<!-- Example on invented data, written to written-deliverables version 1.0 and findings-and-evidence version 1.0. -->

# Northwind Tea Co. checkout audit: euro wallet test orders were charged the sterling figure

**Status:** for review, draft 2 · **As of:** 2026-12-11 ·
**Baseline:** live site shop.northwind-tea.example.com captured 2026-12-11 09:40 to 11:15 Europe/London; theme and shipping settings export of 2026-12-10; owner's pricing sheet of 2026-12-01 ·
**Scope:** cart, checkout and order confirmation emails, in both store currencies ·
**Author:** Claude Code (claude-opus-5-5) for the review lead ·
**Checked by:** the review lead, on draft 2 before its fixes, 2026-12-11; fixes not yet re-checked · **Approved by:** not yet ·
**Supersedes:** draft 1, sent 2026-12-08

Changed during the work: 4 test orders (NW-10412 to NW-10415) were placed in live mode with a company card ending 4417, and refunded on 2026-12-11. They are not part of the shop's starting state.

## Euro wallet test orders were charged the sterling figure; switch the button off for euros now

Both test orders paid in euros (EUR) through the express wallet button were charged the pounds sterling (GBP) number in euros. An Assam tin listed at EUR 16.90 was charged EUR 14.50 (F1, Blocking, Urgent). Every EUR wallet order is probably undercharged the same way, inferred from those 2 orders on one wallet and one phone. A declined card also drops the discount code, so the retry charges full price (F2, Major).

The card payment step showed the listed price for each in-stock product checked, in both stores. Only one card order was paid, in the GBP store, so EUR card charges were not observed.

Draft 2 records 5 defects: 1 Blocking, 2 Major, 1 Minor and 1 Polish. One Major finding, F5, is probable: it is inferred from configuration. The Minor finding, F4, rests on a single report and is unverified. There is 1 decision for the owner (F6: keep the EUR free-shipping threshold until January) and 1 observation (F8). Draft 1's F3, on euro exchange rates, is retracted (see Corrections).

Recommended next step: switch off the wallet button for the EUR store until F1 is fixed, then fix F2 before the last posting date of 18 Dec 2026.

## Question and scope

The owner of Northwind Tea Co. asked whether a shopper can buy, pay and get a correct confirmation in both store currencies before the last posting date for Christmas delivery, 18 Dec 2026.

The areas in scope were these:

- the cart and the three checkout steps, in the GBP and EUR stores;
- the express wallet button, discount codes and gift cards;
- order confirmation emails.

Product pages, search, the wholesale portal and the warehouse's own systems were out of scope.

## Coverage and limits

The checkout paths listed under Method were run in a desktop browser and on one phone, against the owner's pricing sheet. The theme and shipping settings were read from the owner's export.

These were not checked, for the reasons given:

- **EUR card payments.** No card order was paid in the EUR store, to keep live test charges to 4. The EUR card figures in F1 are what the payment step showed, not captured charges.
- **Gift card payment.** The GBP gift card was taken to the payment step but no order was paid with it. The only test gift card was issued in GBP and cannot be used in the EUR store.
- **Other wallets.** The wallet button was tested with one wallet on one phone. No second device was available.
- **F7 on a real phone.** The only phone available is 430 px wide, so F7 was seen only in device emulation at 390 px.
- **Saved addresses.** No test account had a saved address book, so F4 rests on a report alone.
- **Summer dispatch cutoff.** F5 cannot be observed before 28 Mar 2027, when Europe/London moves to one hour ahead of Coordinated Universal Time (UTC).
- **How many EUR wallet orders were undercharged.** Not measured: the order export does not record the payment method.
- **Settlement.** The payment provider's settlement report was not available to us, so F1 rests on the amounts captured in the shop's admin.
- **Accessibility of checkout.** Not asked for, and not checked.

The review lead, who did not write this report, ran the written-deliverables checklist (section 11) on draft 2, before the fixes, on 11 Dec 2026. It failed items 1 (answer), 2 (accuracy), 3 (coverage), 4 (findings) and 7 (format). Draft 2 now fixes each of them, but the checklist has not been run again on the fixes. Draft 2 is not rendered: the review lead needs to look at its PDF export, `2026-12-08-checkout-audit-d2.pdf`, before it is sent. The engagement owner has not approved it.

EUR prices come from a fixed price list that the owner sets; they are not converted from GBP. The owner confirmed this by email on 9 Dec 2026, and the pricing sheet of 1 Dec 2026 shows it. It is a choice, not a finding, and the next reviewer need not raise it.

## Findings

Defects come first, most severe first, then the observation. The decision, F6, is in the next section. F3 was retracted and is listed under Corrections, with its ID.

### F1. The express wallet button charged both EUR test orders the GBP figure in euros

**Kind:** defect · **Severity:** Blocking, Urgent · **State:** Open

**Condition.** At 10:05 Europe/London on 11 Dec 2026, a cart in the EUR store holding one Assam 100 g tin showed EUR 16.90 at the card payment step. The wallet sheet for the same cart showed EUR 14.50, the GBP list price with a euro sign. Test order NW-10412 was captured at EUR 14.50 (admin, order page). Test order NW-10413 was captured at EUR 22.00 for an Earl Grey pouch listed at EUR 25.60. Evidence: `evidence/f1-card-eur.png`, `evidence/f1-wallet-eur.png`.

The table below compares listed prices with the amounts each page showed before paying. It is not a record of captured charges; those are in the paragraph above. All amounts are in major units.

| Product | GBP listed | GBP at card step | EUR listed | EUR at card step | EUR at wallet sheet |
|---|---|---|---|---|---|
| Assam 100 g tin | GBP 14.50 | GBP 14.50 | EUR 16.90 | EUR 16.90 | EUR 14.50 |
| Earl Grey 250 g pouch | GBP 22.00 | GBP 22.00 | EUR 25.60 | EUR 25.60 | EUR 22.00 |
| Matcha whisk set | GBP 18.00 | GBP 18.00 | EUR 21.00 | not measured: out of stock in the EUR store during capture | not measured: out of stock in the EUR store during capture |
| Gift card | GBP 25.00 | GBP 25.00 | EUR 30.00 | EUR 30.00 | not applicable: the wallet button is not offered for gift cards |

**Criterion.** A shopper is charged the listed price in the currency they shop in. The owner's pricing sheet of 1 Dec 2026 sets the EUR prices in the table.

**Effect.** Each of the 2 EUR wallet orders was undercharged by 14%, rounded to the nearest percent. Every EUR wallet order is probably undercharged the same way: inferred from both products tested showing the GBP figure, on one wallet and one phone. Collecting the difference afterwards would mean charging customers again, so the harm is hard to undo.

**Basis:** Observed, in 2 test orders and the screenshots above · **Certainty:** Established

**Recommendation.** Switch off the wallet button for the EUR store now (web developer, a contractor). Then have the button read the EUR price list (payments app vendor).

**Verify.** In the EUR store, the wallet sheet for one Assam tin shows EUR 16.90, and a test order is captured at EUR 16.90.

**Cause.** Not established. The wallet sheet shows the exact GBP figures, so the button probably reads the base price instead of the EUR price list. Basis: inferred from the figures, not checked in the payments app; certainty: probable.

**Wrong if.** The payment provider's settlement report shows EUR 16.90 settled for NW-10412, which would make this a display fault only.

### F2. A declined card removes the discount code, and the retry charges full price

**Kind:** defect · **Severity:** Major · **State:** Open

**Condition.** At 10:40 Europe/London on 11 Dec 2026, code WELCOME10 brought an Earl Grey pouch from GBP 22.00 to GBP 19.80. A wrong expiry date forced a card decline. Checkout reloaded with no code applied and a total of GBP 22.00. The retry was captured at GBP 22.00 (test order NW-10414). Reproduced a second time at 10:52 Europe/London, up to the payment step. Evidence: `evidence/f2-before-decline.png`, `evidence/f2-after-decline.png`.

**Criterion.** The welcome email promises 10% off the first order, and the checkout shows the code as applied until the shopper removes it.

**Effect.** A new customer whose first attempt is declined pays GBP 2.20 more on this basket than promised: the full price instead of 10% off. Whether shoppers notice: likelihood not estimated. A refund of the difference puts it right, so the harm can be undone.

**Basis:** Observed, reproduced twice in one browser · **Certainty:** Established

**Recommendation.** Keep the applied code on the checkout after a failed payment (web developer).

**Verify.** Apply WELCOME10, force a decline, and confirm the code and the GBP 19.80 total are still there.

**Cause.** Not established.

**Wrong if.** The code stays applied after a decline in a second browser, which would make this specific to the browser used.

### F5. The same-day dispatch cutoff is probably read as UTC, so it runs an hour late from 28 Mar 2027

**Kind:** defect · **Severity:** Major, probable · **State:** Open

**Condition.** The shipping settings export (`shipping-settings.json`, line 14) stores the dispatch cutoff as 16:00 with no zone. The platform's admin help text says this field is read as UTC. Product pages say "Order by 16:00 for same-day dispatch", naming no zone. From 28 Mar 2027 to 31 Oct 2027, Europe/London runs one hour ahead of UTC, so 16:00 UTC is 17:00 Europe/London.

**Criterion.** The product pages promise same-day dispatch for orders placed by 16:00. The warehouse's last collection is at 16:00 Europe/London, per the owner's warehouse schedule.

**Effect.** For about 7 months, from 28 Mar 2027 to 31 Oct 2027, orders placed between 16:00 and 17:00 Europe/London would be promised same-day dispatch the warehouse cannot meet. Those shoppers would not get the dispatch they were promised. Their parcels would arrive a day late: a broken promise, but a recoverable one.

**Basis:** Inferred from the stored cutoff and the admin help text · **Certainty:** Probable. Observing a product page between 16:00 and 17:00 Europe/London on 29 Mar 2027, or a written answer from the platform's support, would settle it.

**Recommendation.** Before 28 Mar 2027, set the cutoff in a field that takes a time zone, if the platform has one. Otherwise schedule a change to 15:00 UTC for 28 Mar 2027, and back to 16:00 UTC for 31 Oct 2027 (web developer).

**Verify.** At 16:30 Europe/London on 29 Mar 2027, a product page shows next-day dispatch.

**Cause.** The cutoff was probably entered as a London time in winter, when Europe/London and UTC coincide. Basis: inferred, not confirmed with whoever set it; certainty: probable.

**Wrong if.** The platform reads the field in the store's own time zone, and its help text is out of date.

### F4. Shoppers with a saved address reportedly cannot edit the postcode at checkout

**Kind:** defect · **Severity:** Minor, unverified · **State:** Open

**Condition.** The customer service lead reported on 9 Dec 2026 that 6 contact-form messages in November 2026 said the postcode field was locked for a saved address (message to the review lead, 9 Dec 2026). We could not reproduce it: no test account had a saved address.

**Criterion.** The account page promises "You can change any saved address at checkout" (theme export, `locales/en.json`, line 212).

**Effect.** If true, a shopper has to add a whole new address to change a postcode. The right outcome is still reached, with friction.

**Basis:** Reported by the customer service lead, from customer messages we have not seen · **Certainty:** Unverified. Reproducing it in a test account with a saved address would settle it.

**Recommendation.** The customer service lead forwards 2 of the messages with personal details removed. The web developer reproduces it, and fixes it if confirmed.

**Verify.** In an account with a saved address, change the postcode at the shipping step and see the new postcode on the order.

**Cause.** Not established.

**Wrong if.** The postcode field is editable in a test account with a saved address.

### F7. The cart count badge overlaps the basket icon at 390 px wide

**Kind:** defect · **Severity:** Polish · **State:** Open

**Condition.** At 390 px wide, the item count badge covers the lower-left corner of the basket icon. The count stays legible. Captured at 10:50 Europe/London in device emulation. Evidence: `evidence/f7-390px.png`.

**Criterion.** The theme's design file places the badge above and to the right of the icon, clear of it.

**Effect.** Cosmetic. No effect on any outcome.

**Basis:** Observed in device emulation · **Certainty:** Established

**Recommendation.** Position the badge relative to the icon's size at narrow widths (web developer).

**Verify.** On a phone 390 px wide, the badge sits clear of the icon.

**Cause.** Not established.

**Wrong if.** On a real phone 390 px wide, the badge sits clear, which would make this an emulation artefact.

### F8. The owner's analytics export records 71% of November 2026 checkout sessions on mobile devices

**Kind:** observation

**Condition.** The export covers 1 Nov 2026 to 30 Nov 2026 (`evidence/analytics-2026-11.csv`, row "mobile"). It counts only the sessions the analytics tool recorded, so the share among all shoppers is probable at most. It bears on F1, which was observed on a phone, and F7, which appears at phone width. No action is asked.

**Basis:** Documented, in the owner's analytics export · **Certainty:** Established for what the export records

## Decisions for the owner

One decision is open. It has no severity, because either choice can be right.

### F6. Keep the EUR free-shipping threshold at EUR 40.00 until 4 Jan 2027, then raise it to EUR 46.00

**Kind:** decision · **State:** Open

**Condition.** Free shipping starts at GBP 40.00 in the GBP store and EUR 40.00 in the EUR store (site banner and shipping step, both stores). The EUR price list sits above the GBP list by a ratio of 1.164 to 1.166 on the Assam and Earl Grey rows in F1. A EUR shopper reaches free shipping with a smaller basket. The owner's carrier rate card prices a parcel from the EUR store at EUR 9.80 and one from the GBP store at GBP 4.20.

**Question.** Should the EUR threshold stay at EUR 40.00, or rise so that it buys the same basket as the GBP one?

The options are these:

- **Keep EUR 40.00.** For: no change to banners or the December parcel inserts during the busiest weeks. Against: the shop pays EUR 9.80 shipping on smaller EUR baskets.
- **Raise to EUR 46.00.** GBP 40.00 at the price-list ratio is EUR 46.55 to EUR 46.62; rounded down to the whole euro, EUR 46.00. For: the same basket earns free shipping in both stores. Against: EUR shoppers may read it as a price rise just before Christmas.

**Recommendation.** Keep EUR 40.00 until 4 Jan 2027, then raise it to EUR 46.00 with the January banner change. The recommendation assumes the price-list ratio and the carrier rates stay as they are in January. If the carrier raises the EUR store's parcel rate, the case for an earlier change grows.

**Who decides.** The owner, before the January banner change.

**Basis:** Observed, at checkout in both stores; the parcel rates are documented in the carrier rate card · **Certainty:** Established

## Worklist

The fixes, in the order to do them. The decision in F6 is not a fix and is not listed.

| Order | Finding | Fix | Owner |
|---|---|---|---|
| 1 | F1 | Switch off the wallet button for the EUR store | Web developer |
| 2 | F1 | Make the wallet button read the EUR price list, then switch it back on | Payments app vendor |
| 3 | F2 | Keep the applied code after a failed payment | Web developer |
| 4 | F5 | Move the dispatch cutoff to a zoned field, or schedule the two changes, before 2027-03-28 | Web developer |
| 5 | F4 | Forward 2 of the reported messages, reproduce, fix if confirmed | Customer service lead, then web developer |
| 6 | F7 | Reposition the cart count badge at narrow widths | Web developer |

## Corrections

Draft 2 retracts one finding of draft 1 and makes six other changes.

### F3. EUR prices are converted from GBP at an out-of-date exchange rate (retracted)

**Kind:** defect · **Severity in draft 1:** Major · **State:** Retracted

**What draft 1 said.** EUR prices were converted from GBP at an out-of-date rate. Basis: inferred, from comparing EUR prices with a published reference rate; certainty: probable.

**What was true.** EUR prices are not converted at all. They come from the owner's fixed EUR price list (pricing sheet of 1 Dec 2026), and every EUR price in the F1 table matches that list. The finding assumed a conversion without checking how EUR prices are set. F3 keeps its ID and is not reused.

The other changes from draft 1 are these:

- **F5 rose from Minor to Major.** Shoppers would not get the dispatch they were promised for about 7 months. Under the boundary question in findings-and-evidence section 5, a broken but recoverable promise is Major.
- **F1's title now says what was observed,** in 2 test orders. Draft 1 stated it for every EUR wallet order; that wider claim is now marked probable, in F1's effect.
- **F6's higher option changed from EUR 47.00 to EUR 46.00.** Draft 1 derived it from the same reference rate as F3. Draft 2 uses the owner's price-list ratio. F6 is now titled by its recommendation.
- **F8 is new.** It comes from the analytics export the owner sent on 9 Dec 2026.
- **The counts in the summary changed.** Draft 1 had 6 defects: 1 Blocking, 2 Major, 2 Minor, 1 Polish. Draft 2 has 5: 1 Blocking, 2 Major, 1 Minor, 1 Polish.
- **F1, F2 and F7 were observed again** on the live site on 11 Dec 2026. F4 and F5 cannot be observed (see Coverage and limits). Their records were reread against the customer service lead's report and the settings export of 10 Dec 2026.

## Method

The steps below were run on 11 Dec 2026 between 09:40 and 11:15 Europe/London.

1. In each store, add each product in the F1 table to the cart, and compare the cart and each checkout step with the pricing sheet.
2. In each store, apply WELCOME10 alone. In the GBP store, apply it with the GBP gift card, up to the payment step.
3. Pay by wallet on the phone: one Assam tin in the GBP store (NW-10415), and one Assam tin and one Earl Grey pouch in the EUR store (NW-10412, NW-10413).
4. Pay by card once in the GBP store, after forcing a decline with a wrong expiry date (NW-10414).
5. Read each confirmation email against the order in the admin.
6. Read the theme and shipping settings export for prices, codes, account-page text and the dispatch cutoff.

Tools: a desktop browser (Chromium, version 143) at 1,440 px wide and in device emulation at 390 px, and one phone with its built-in wallet. Orders were paid with a company card ending 4417 and refunded the same day. Severity follows findings-and-evidence section 5; no skill scale was used, so no mapping is needed.

## Verification

Each fix can be checked where the shopper meets it, as follows.

| Finding | Check | Where |
|---|---|---|
| F1 | Wallet sheet and captured amount show EUR 16.90 for one Assam tin | EUR store, phone with a wallet |
| F2 | Code and GBP 19.80 total survive a forced decline | GBP store, any browser |
| F5 | Next-day dispatch shown at 16:30 Europe/London on 2027-03-29 | Any product page |
| F4 | Postcode editable for a saved address | Test account with a saved address |
| F7 | Badge clear of the icon at 390 px wide | Cart icon, real phone |

## What works

These were checked on 11 Dec 2026 and found sound, so they need not be examined again:

- the card payment step showed the listed price for each in-stock product in the F1 table, in both stores (`evidence/card-step-gbp.png`, `evidence/card-step-eur.png`);
- the one paid card order, NW-10414, was captured at GBP 22.00, the listed price, apart from the lost code in F2;
- the GBP wallet sheet showed GBP 14.50 for one Assam tin, and order NW-10415 was captured at GBP 14.50 (`evidence/wallet-gbp.png`);
- the value-added tax (VAT) line on the 2 GBP orders, NW-10414 and NW-10415, matched the pricing sheet;
- WELCOME10 took 10% off the total shown at the payment step on a first attempt, in both stores;
- the GBP gift card was accepted at the GBP payment step, alone and with WELCOME10, and reduced the total shown by its balance (`evidence/giftcard-gbp.png`);
- all 4 confirmation emails arrived within 2 minutes, with totals that matched the captured amounts.

## Owner's response

The owner replied to draft 1 by email on 9 Dec 2026. As reported by the owner, the points below summarize that reply:

- EUR prices come from a fixed price list, not from conversion. This led to the retraction of F3.
- The owner asked the payments app vendor for a fix to F1 on 9 Dec 2026. The wallet button was still on in the EUR store at capture on 11 Dec 2026.
- The owner sent the November analytics export, recorded as F8.

## Appendix

The evidence files below sit in `evidence/` beside this report.

| File | Supports | Captured |
|---|---|---|
| `f1-card-eur.png` | F1 | 2026-12-11 10:05 Europe/London |
| `f1-wallet-eur.png` | F1 | 2026-12-11 10:06 Europe/London |
| `f2-before-decline.png` | F2 | 2026-12-11 10:40 Europe/London |
| `f2-after-decline.png` | F2 | 2026-12-11 10:41 Europe/London |
| `f7-390px.png` | F7 | 2026-12-11 10:50 Europe/London |
| `card-step-gbp.png` | What works | 2026-12-11 09:55 Europe/London |
| `card-step-eur.png` | What works | 2026-12-11 10:02 Europe/London |
| `wallet-gbp.png` | What works | 2026-12-11 10:20 Europe/London |
| `giftcard-gbp.png` | What works | 2026-12-11 10:30 Europe/London |
| `shipping-settings.json` | F5 | export of 2026-12-10 |
| `locales/en.json` | F4 | export of 2026-12-10 |
| `analytics-2026-11.csv` | F8 | export of 2026-12-09 |

The abbreviations used are these:

- EUR: euro;
- GBP: pound sterling;
- px: pixels;
- UTC: Coordinated Universal Time;
- VAT: value-added tax.
