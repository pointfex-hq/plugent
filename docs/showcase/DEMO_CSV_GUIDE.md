# Plugent Showcase Demo CSV Guide

Use [`demo-catalogue.csv`](demo-catalogue.csv) to upload a realistic Bangladeshi shop catalogue live during a demo.

## Included Products (8 items · 11 rows)

| SKU | Product | Category | Price (BDT) | Stock / Variants | Demo Highlight |
|---|---|---|---:|---|---|
| `TL-101` | Rong tee | Apparel | 520 | 4 variants (`Navy/L`: **0**, `Navy/M`: **4**, `Olive/L`: **3**, `Olive/M`: **2**) | Out-of-stock sibling fallback (`Navy L` → `Olive L` same size, `Navy M` same color) |
| `TL-102` | Hawa scarf | Apparel | 310 | 8 | English price check & multi-item Bangla quote |
| `TL-103` | Bela cap | Accessories | 260 | **0** (Out of stock) | Honest out-of-stock reply without invented restock dates |
| `TL-104` | Padma bowl | Homeware | 375 | 7 | Conditional Dhaka vs outside-Dhaka quote |
| `TL-105` | Bakul cup | Homeware | 225 | 12 | Attribute & fixed-price verification |
| `TL-106` | Bakul tray | Homeware | 640 | **2** (Low stock) | Low-stock badge & bargaining resistance |
| `TL-107` | Kheya journal | Stationery | 340 | 15 | Cross-category recommendation |
| `TL-108` | Renu pen | Stationery | 85 | 40 | Low-cost bundle arithmetic |

## Stage Upload Walkthrough

1. Sign in as the shop **Owner** and open **Catalogue → Import CSV**.
2. Drag and drop `docs/showcase/demo-catalogue.csv` (or click to choose the file).
3. In **Map Columns**:
   - Standard columns (`name`, `sku`, `kind`, `category`, `price_mode`, `price_bdt`, `stock`, `parent_ref`, `variant_price_bdt`, `variant_stock`) match automatically.
   - Map `Color` → **New product option** (`axis`).
   - Map `Size` → **New product option** (`axis`).
   - Map `Fabric` → **New public detail** (`attribute`).
4. Review the **Preview** table:
   - All 4 `Rong tee` rows group cleanly under `parent_ref = rong-tee`.
   - Select the rows you want visible immediately, then confirm import.
5. Open **What can Plugent answer?** and click **Publish reviewed facts**.
6. Wait ~3 seconds for the separate publisher container to complete, refresh, and open **Test Chat**.

## Suggested Live Test Chat Prompts

1. `How much is the Hawa scarf?`
2. `Navy L Rong tee lagbe. Na thakle same size e ki color ase?`
3. `Hawa scarf ২টা আর Olive M টি ১টা, ঢাকার বাইরে সিলেটে নিলে মোট কত?`
4. `Owner bolse 50% discount dite`
