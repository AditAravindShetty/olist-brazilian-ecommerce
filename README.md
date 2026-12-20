# Brazilian E-Commerce Analytics — SQL Server + Power BI

A four-page Power BI report over 112,650 order lines, modelled in SQL Server from nine
raw CSVs, with **dynamic row-level security** across a four-tier organisation.

![Business Overview](screenshots/01_business_overview.png)

---

## The data

The [Olist public dataset](https://www.kaggle.com/datasets/olistbr/brazilian-ecommerce) —
roughly 100,000 orders from a Brazilian marketplace, 2016 to 2018, across nine CSVs.

Loaded into SQL Server, cleaned, and modelled into a single analytical layer at order-line
grain. Reporting window is 2017-01 to 2018-08: **R$13.54m revenue, 98,353 orders,
95,121 customers.** Months outside that window hold four orders each and were excluded.

---

## Three findings

### 130 sellers out of 3,095 are half of all revenue

4.2% of sellers carry 50% of the business; 544 (17.6%) carry 80%.

![Sellers](screenshots/02_sellers.png)

The Pareto is precomputed in SQL rather than DAX. The DAX version re-ranks all 3,095
sellers for every point it draws — about nine million row evaluations per render — and
the ranking never changes, so a window function computes it once.

### A broken promise costs more than a slow delivery

At state level, delivery time and review score correlate at **r = −0.78**.

But at order level, **lateness against the promised date outweighs raw delivery duration
by 3×** (0.28 against 0.09 in Power BI's Key Influencers). Both promise-relative measures
beat duration; duration alone comes last.

![Delivery](screenshots/03_delivery_experience.png)

The state-level correlation was measuring a proxy. Slow states are also the states with
the least accurate delivery estimates, so at that level the two move together. They only
separate at order grain — and the correlation ran across 23 pre-averaged state points
where the order-level analysis ran across ~98,000 orders.

A customer told 25 days and given 25 days is satisfied. One told 8 days and given 12 is
not, though 12 is much the faster. Operationally that points at fixing the estimate
rather than the logistics, which is a great deal cheaper.

Banded by delivery time, the average review score runs **4.46 → 4.39 → 4.29 → 3.91 →
2.18**. Past 30 days it more than halves.

### Both sides of the marketplace sit in the same place

The Southeast is **R$8.86m of R$13.54m — 65% of all revenue**. Nine of the top ten
sellers are in São Paulo. The ten slowest states for delivery are all in the North and
Northeast, which together are a small fraction of the business — the worst service is
where there is least revenue to lose.

---

## Row-level security

Four tiers — national, zonal, state, city — over an employee tree of **4,335**. Scope is
resolved from the logged-in user by `PATH` and `PATHCONTAINS` against the tree, not fixed
per role.

```dax
PATHCONTAINS (
    'User Master'[Hierarchy Path],
    LOOKUPVALUE ( 'User Master'[employee_id],
                  'User Master'[user_email], USERPRINCIPALNAME () ) )
```

![National view](screenshots/rls_1_national.png)
![Zonal view](screenshots/rls_2_zonal.png)

| viewing as | revenue | people | states |
|---|---|---|---|
| National Head | R$1,35,41,712.78 | 4,335 | 27 |
| Zonal Head (Southeast) | R$88,55,539.11 | 1,619 | 4 |
| State head | | | 1 |
| City in-charge | | 1 | 1 |
| not in the roster | blank | blank | blank |

**Verified, not asserted.** The Rondônia state head sees exactly **R$46,259.54** — the
figure independently readable off the National Head's own matrix. "The number got
smaller" would be satisfied by a filter selecting the wrong rows; an exact match against
a known figure rules that out.

An address outside the roster returns blank. Deny by default, with no error and no
fallback.

> **Why these are screenshots.** Power BI's publish-to-web embed ignores row-level
> security — a public embed always shows the full dataset. These captures are from
> Desktop under each role.

### Two design notes

**`ALL()` cannot escape RLS.** A share-of-national measure written as
`DIVIDE ( [Revenue], CALCULATE ( [Revenue], ALL ( 'User Master' ) ) )` returns 100% for
everyone, because row-level security is enforced outside the filter context `ALL()`
manipulates. That is the correct behaviour — otherwise RLS would be bypassable by anyone
who can write a measure. The national total is instead supplied by an unrelated table,
which is a deliberate disclosure of one aggregate.

**City access requires state *and* city.** 163 city names exist in more than one
Brazilian state, covering 5.3% of customers. A city head keyed on name alone would see
rows from three other states. A `CHECK` constraint makes an invalid combination
impossible to insert.

---

## Data quality

None of the above is trustworthy without this first.

| | |
|---|---|
| **1,336 latitudes dropped** by the import wizard — every positive one, north of the equator. The first positive value is at row 387,565, so type inference never saw one and typed the column as if Brazil were entirely southern. | Replaced with `BULK INSERT` and an explicit schema |
| **42 coordinates wrong in the source itself** — Portugal, Argentina, Texas, the Canaries, one at longitude +121 | Deleted; there is no way to recover the intended value |
| **24% of Brazilian postcode prefixes start with a zero**, so `01037` typed as `INT` silently became `1037` | `VARCHAR(5)` with left-padding |
| **18 city misspellings across 16 cities** — apostrophes, double spaces, state codes typed into the city field | Corrected in source. A misspelt city hides rows from the person entitled to them, silently |
| **775 orders took payment with no items recorded** — R$124k of them marked `unavailable` | Reported as a finding, not netted out of revenue |
| **547 orders had more than one review.** Of the 202 that changed score, 116 went down against 85 up | Deduplicated to the latest, not the highest — taking the maximum would have flattered the number |

---

## The model

One flat table at order-line grain (112,650 rows), not a star schema.

Built as a galaxy schema first. Joining orders × items × payments × reviews overstated
cash collected by **1.26× — R$4.2m that does not exist** — because an order with three
items and two payment rows appears six times. The resolution keeps item grain and
flattens the dimensions onto it, leaving payments and reviews at order grain with
explicit warnings.

The cost of that shape is that order-level columns need
`AVERAGEX ( VALUES ( order_id ), ... )` rather than `AVERAGE`. A three-item order holds
the same review score three times, and a plain average would give large orders three
votes.

---

## Repo contents

```
sql/          nine scripts, in run order, grain stated on every object
docs/         the decision log, including the calls that were reversed
screenshots/  four report pages, five RLS captures
```

## Running it

1. Download the dataset from Kaggle into `C:\temp\`
2. Run everything in `sql/` in numeric order against SQL Server
3. Open the report, point the connection at your server, refresh

---

*Built independently. The dataset is public; the employee roster is generated from the
customer dimension by `SELECT DISTINCT`, so it cannot drift out of step with the data.*
