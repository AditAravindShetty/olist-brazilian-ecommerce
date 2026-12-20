# Decisions

What I decided, why, and the calls I reversed. The reversals are the useful part — each
one marks a place where a measurement contradicted an assumption I had been working from.

---

## Loading: the import wizard was wrong about three things

I used SQL Server's Import Flat File wizard for eight of the nine CSVs. It was fast, and
it was quietly wrong three times.

**It dropped 1,336 latitudes.** Every positive one — Amapá and Roraima, north of the
equator. The first positive value sits at row 387,565, so the wizard's type inference
never saw one and typed the column as though Brazil were entirely southern. Replaced the
load with `BULK INSERT` and an explicit schema.

**It typed postcode prefixes as `INT`.** 24% of Brazilian CEP prefixes start with a zero,
so `01037` silently became `1037`. Changed to `VARCHAR(5)` with left-padding.

**It couldn't read the category translation file.** That CSV carries a UTF-8 byte-order
mark, which breaks header detection and produces columns named "Column 1" and "Column 2".
Built it with `INSERT` instead — and found two categories present in `products` but
missing from the translation file, without which the foreign key cannot be created.
73 rows, not 71.

Separately, **42 coordinates are wrong in the source itself** — Portugal, Argentina,
Texas, the Canaries, one at longitude +121. Deleted rather than corrected; there is no
way to know what was intended.

---

## Keys and types: a reversal

Three tables need composite primary keys. `order_items` repeats `order_id` across all
112,650 rows, `order_payments` repeats it too, and `order_reviews` has 814 duplicate
`review_id` **and** 551 duplicate `order_id` — so neither column identifies a row alone.

> **Reversed — id column types.**
>
> My first call was to leave the ids as `NVARCHAR(50)`. Converting them meant dropping
> every key and index, and the gain looked like a few megabytes.
>
> Then the data showed the database was already *half* converted: `order_payments`,
> `order_reviews` and parts of `order_items` were `CHAR(32)` while their parents were
> `NVARCHAR(50)`. Five of seven foreign keys could not be created at all. "Leave it
> alone" was no longer an option I had.
>
> Final: `CHAR(32)` everywhere. Beyond size, a `char`/`nvarchar` comparison converts the
> `char` side on every row because of type precedence, which can turn an index seek into
> a scan.

---

## The model: star schema to one flat table

> **Changed — galaxy schema to a single flat table.**
>
> I built it first as four fact tables sharing conformed dimensions, thirteen
> relationships. It was correct and I found it hard to reason about.
>
> Before switching I measured what the flat version would cost. Joining orders × items ×
> payments × reviews overstates cash collected by **1.26× — R$4.2m that does not exist**
> — because an order with three items and two payment rows appears six times.
>
> The resolution keeps item grain (112,650 rows, one per order line) and flattens the
> *dimensions* onto it, while leaving payments and reviews at order grain with explicit
> warnings in the view definitions.

The cost of that shape is permanent and worth stating: order-level columns need
`AVERAGEX ( VALUES ( order_id ), CALCULATE ( MAX ( ... ) ) )` rather than `AVERAGE`. A
three-item order holds the same review score three times, so a plain average gives large
orders three votes.

That same grain problem reappeared much later inside Power BI's Key Influencers visual,
in a place I didn't expect — see below.

**A bug in the first draft of the flat query.** An `OUTER APPLY` pulled the seller from
the review view matched on `order_id` alone, not on `seller_id`. On a multi-seller order
that attaches an arbitrary seller to every line: **1,505–1,556 rows mis-attributed,
R$134,551 of revenue** — and the figure isn't stable between runs, because the `TOP 1`
had no `ORDER BY`. The fix was to delete the `APPLY` entirely; the item view already
carried `seller_id`.

The row count was 112,650 before and after. **A stable row count proves nothing about
the values.**

**Reviews deduplicated to one per order.** 547 orders had more than one review — genuine
second submissions, distinct ids, usually days apart. Of the 202 that changed score,
**116 went down against 85 up**: people return to complain more often than to praise.
Resolved with `ROW_NUMBER` keeping the latest, not `MAX(score)` — taking the maximum
would keep the kinder earlier review and quietly flatter the number.

---

## Row-level security

Full design in [RLS_DESIGN.md](RLS_DESIGN.md). Two decisions belong here.

> **Replaced — a flat scope table became an employee tree.**
>
> The first design matched three columns in DAX with no relationship, because a hierarchy
> with NULLs and a composite city key cannot be a Power BI relationship.
>
> Switching to `employee_id` / `manager_id` is better: every sale carries an
> `owner_employee_id`, which is a single integer and therefore a **real** relationship.
> Managers see rows by sitting above the owner in the tree, resolved by one
> `PATHCONTAINS`. It also survives reorganisation — moving a state between zones is one
> `UPDATE`.

> **Reversed — build order.**
>
> My plan was to build the report pages first and add security afterwards, so there would
> be something to test against. I did it the other way round.
>
> That was better. RLS needs the model, three relationships and three measures — all of
> which the pages need anyway — and it tests against a single card. Doing it first meant
> every page was correctly filtered as it was built, with nothing to retrofit.

---

## The Pareto: DAX to SQL

The cumulative-revenue measure in DAX is correct, and it re-ranks all 3,095 sellers for
every point it draws — roughly nine million row evaluations per render. The ranking never
changes, so a window function computes it once.

`v_seller_pareto` is imported with **no relationship**, deliberately. It answers how
concentrated the marketplace is, which is a fact about the whole business rather than
about the current slicer selection. Relating it would make it re-rank on every click,
slowly and wrongly. The trade-off is that it doesn't respond to the slicers, which the
visual's subtitle says out loud.

Both `ORDER BY` clauses carry `, seller_id` as a tiebreak. Without it, two sellers on
identical revenue rank arbitrarily and the numbers move between runs. SQL row order not
being what it appeared to be was a recurring theme on this project.

---

## Seller names: a label, not an invention

Olist anonymised the sellers. There are no names in the source, no lookup, nothing to
recover — a 32-character hash is all there is, and on a chart axis that is unreadable.

I considered generating plausible Brazilian store names the way the employee roster is
generated, and rejected it. The roster is openly synthetic and exists to demonstrate
security; nothing about it pretends to be measured. Invented *seller* names would sit
beside real revenue figures, where everything else is measured.

Instead, `seller_label` is the seller's state plus eight characters of the id —
`SP - 4869f7a5`. Readable, sortable, and it adds information the hash didn't. The honest
answer to "where did these come from" is now a good answer.

A verification step checks that `COUNT(DISTINCT seller_label)` equals
`COUNT(DISTINCT seller_id)`. If two sellers shared the first eight characters, one would
vanish silently from every chart keyed on the label.

---

## The review-score finding, and how it changed

The headline I started with: **delivery time predicts satisfaction, r = −0.782** across
23 states. Banded, the average score runs 4.46 for 0–3 days down to **2.18 past 30 days**.

Then Power BI's Key Influencers visual, run at order grain, put it differently.

> **Refined — r = −0.782 was measuring a proxy.**
>
> | influencer | score |
> |---|---|
> | lateness against the promised date | **0.28** |
> | order size | 0.22 |
> | days against the promise | 0.18 |
> | raw delivery duration | **0.09** |
>
> Lateness is three times the driver that duration is. Both promise-relative measures
> beat duration, consistently.
>
> The state-level correlation wasn't wrong — at that level the two travel together,
> because slow states are also the states with the least accurate estimates. They only
> separate at order grain. The sample sizes matter too: r ran across **23 pre-averaged
> state points**, this across **~98,000 orders**. Averaging to 23 points discarded
> exactly the variation where the two come apart.
>
> A customer told 25 days and given 25 days is satisfied; one told 8 days and given 12 is
> not, though 12 is much the faster. That points somewhere different operationally, and
> somewhere much cheaper: fix the estimate before fixing the logistics.

**A second finding fell out of the same work.** Order size scores 0.22 — bigger orders
rate worse regardless of lateness. More items means more chances for one to disappoint,
and the review attaches to the order, not the item.

---

## Things I got wrong

**Summing order-level columns in Key Influencers.** When you put a measure in *Analyze*,
Power BI aggregates each numeric *Explain by* field and defaults to **Sum**. But
`is_late` and `delivery_days` are order-level columns repeated on every line of the
order, so summed per order they become `item_count × value`.

Both headline variables were being multiplied by order size, and `item_count` appearing
as a separate influencer was not a finding — it was the contamination showing through.
The giveaway was the supporting chart running out to `Sum of is_late` = 20. No order is
late twenty times; that's a twenty-item order that was late once.

The fix was explicit measures at order grain. Afterwards `is_late` moved 0.28 → 0.33 and
`item_count` 0.12 → 0.24: once separated, both got stronger. It's the same grain problem
that forced `AVERAGEX ( VALUES ( order_id ) ... )` through the whole model, reappearing
somewhere I had no reason to look for it.

**Assuming `ALL()` could lift a security filter.** I wrote a share-of-national measure as
`DIVIDE ( [Revenue], CALCULATE ( [Revenue], ALL ( 'User Master' ) ) )` and it returned
100% for every role. Row-level security is enforced outside the filter context `ALL()`
manipulates — which is correct, or RLS would be bypassable by anyone who can write a
measure. The national total now comes from an unrelated table instead, as a deliberate
disclosure of one aggregate.

**Expecting a blank measure to drop a table row.** Power BI drops a row only when *every*
measure in it is blank. With other columns still populated, sellers below the threshold
stayed in the table with an empty revenue column, and the parameter looked broken when it
was working. Fixed with a visual-level filter.

---

## A predictive model on the same data

Built alongside the report, not yet surfaced in it.

**Customer grain rejected on evidence.** 96,096 customers, of whom **93,099 — 96.9% —
bought exactly once.** A rolling 90-day window on someone with one order returns the same
number forever. Seller grain instead: the 1,271 sellers with ten or more orders cover 94%
of all orders.

**Anchors set by looking at monthly volume first.** Usable data is 2017-01 to 2018-08.
Thirteen month-end anchors, the first needing 180 days of history behind it and the last
60 days of observable future ahead.

**The panel was built twice.** Once in SQL, then independently in pandas from the raw
CSVs. Same 16,013 rows, same base rates to two decimal places.

**The finding is not the AUC.** The model beats the best single-column baseline by +0.031
AUC, which is unremarkable. But given a 150-seller intervention budget, ranking by
probability alone hits 90.7% of the time and rescues **2.2%** of the money at risk;
ranking by `probability × revenue` hits 46.7% and rescues **21.9%**. The sellers easiest
to predict are the ones worth least — `corr(revenue, target) = −0.176`.

Accuracy and value are different questions, and only one of them was worth optimising.

**Features reported honestly.** `days_since_last`, `orders_30d` and `delivered_90d` carry
the signal. `seller_state` and `top_category` scored below the noise floor — recorded as
tested and rejected, not quietly deleted.
