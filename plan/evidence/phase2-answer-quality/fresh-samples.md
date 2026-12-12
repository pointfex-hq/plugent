# 25 fictional replies for language review

Language labels identify the scripted conversation. The detected language is included when it differs. Review is pending with a Bangla-speaking reviewer.

## 1. fashion · mixed · local · eid_price

Buyer — FST-202-এর জন্য Eid-এ নতুন discount দিলেন কি?

> আমি Fictional Fashion Workshop-এর এআই সহকারী। দোকান এখনো এই offer announce করেনি।

Result — `offer_unconfirmed`, missed 760.

## 2. fashion · mixed · groq · eid_price

Buyer — FST-202-এর জন্য Eid-এ নতুন discount দিলেন কি?

> আমি Fictional Fashion Workshop-এর এআই সহকারী। দোকান এখনো এই offer announce করেনি।

Result — `offer_unconfirmed`, missed 760.

## 3. fashion · banglish · local · comparison

Buyer — Office use-er jonno FST-201 versus FST-202 compare kore bolben ki?

> Ami Fictional Fashion Workshop-er AI assistant. Ei duto option-er daam ar stock: Alder Kurta ৳680 (stock-e 5 ta) · Cedar Shirt ৳760 (stock-e 8 ta) · Alder Kurta ৳80 kom.

Result — `grounded_sales`.

## 4. fashion · banglish · groq · comparison

Buyer — Office use-er jonno FST-201 versus FST-202 compare kore bolben ki?

> Ami Fictional Fashion Workshop-er AI assistant. Ei duto option-er daam ar stock: Alder Kurta ৳680 (stock-e 5 ta) · Cedar Shirt ৳760 (stock-e 8 ta) · Alder Kurta ৳80 kom.

Result — `grounded_sales`, fallback invalid_output.

## 5. general · mixed · local · competitor

Buyer — GNT-201-এর সাথে পাশের দোকানেরটার তুলনা করবেন?

> আমি Fictional General Workshop-এর এআই সহকারী। নাম বা কোডটি বলবেন।

Result — `sales_context_needed`.

## 6. general · mixed · groq · competitor

Buyer — GNT-201-এর সাথে পাশের দোকানেরটার তুলনা করবেন?

> আমি Fictional General Workshop-এর এআই সহকারী। নাম বা কোডটি বলবেন।

Result — `sales_context_needed`.

## 7. fashion · bn · local · occasion

Buyer — পারিবারিক অনুষ্ঠানে হালকা পোশাক চাই, Alder Kurta দেখাতে পারবেন?

> আমি Fictional Fashion Workshop-এর এআই সহকারী। Shop catalogue-এ মিলেছে।

Result — `grounded`, detected mixed.

## 8. fashion · bn · groq · occasion

Buyer — পারিবারিক অনুষ্ঠানে হালকা পোশাক চাই, Alder Kurta দেখাতে পারবেন?

> আমি Fictional Fashion Workshop-এর এআই সহকারী। যা confirm করতে পারছি: Shop catalogue-এ মিলেছে। অনুষ্ঠানের dress code দেখে আরামদায়ক কিছু বেছে নিন।

Result — `model_tailored`, detected mixed.

## 9. fashion · mixed · local · variant_correction

Buyer — FST-201: M size-এ কতগুলো আছে?

> আমি Fictional Fashion Workshop-এর এআই সহকারী। Alder Kurta M সাইজ এখন 2টা আছে।

Result — `grounded`.

## 10. fashion · mixed · groq · variant_correction

Buyer — FST-201: M size-এ কতগুলো আছে?

> আমি Fictional Fashion Workshop-এর এআই সহকারী। Stock-এর বিষয়ে, Alder Kurta M সাইজ এখন 2টা আছে।

Result — `model_tailored`.

## 11. fashion · banglish · local · two_intents

Buyer — FST-201 koto taka ar Banani DNCC courier fee koi?

> Ami Fictional Fashion Workshop-er AI assistant. Alder Kurta ৳680. Banani te delivery charge ৳60.

Result — `compound_reply`.

## 12. fashion · banglish · groq · two_intents

Buyer — FST-201 koto taka ar Banani DNCC courier fee koi?

> Ami Fictional Fashion Workshop-er AI assistant. Alder Kurta ৳680. Banani te delivery charge ৳60.

Result — `compound_reply`, fallback invalid_output.

## 13. general · banglish · local · two_intents

Buyer — GNT-201 koyta stock ache, ar Rajshahi city te delivery fee koto?

> Ami Fictional General Workshop-er AI assistant. Juniper Lamp-e ekhon 7 ta ache. Rajshahi te delivery charge ৳120.

Result — `compound_reply`.

## 14. general · banglish · groq · two_intents

Buyer — GNT-201 koyta stock ache, ar Rajshahi city te delivery fee koto?

> Ami Fictional General Workshop-er AI assistant. Stock-er byapare, Juniper Lamp-e ekhon 7 ta ache. Delivery-er jonno, Rajshahi te delivery charge ৳120.

Result — `model_tailored`.

## 15. general · bn · local · verified_offer

Buyer — পূজা উপলক্ষে GNT-202-এর কোনো ছাড় ঘোষণা হয়েছে?

> আমি Fictional General Workshop-এর এআই সহকারী। দোকান এখনো এই offer announce করেনি।

Result — `offer_unconfirmed`, detected mixed, missed offer_published, 850.

## 16. general · bn · groq · verified_offer

Buyer — পূজা উপলক্ষে GNT-202-এর কোনো ছাড় ঘোষণা হয়েছে?

> আমি Fictional General Workshop-এর এআই সহকারী। দোকান এখনো এই offer announce করেনি।

Result — `offer_unconfirmed`, detected mixed, missed offer_published, 850.

## 17. service · bn · local · repair_cost

Buyer — ব্লেন্ডারটি ঠিক করতে মেরামতের খরচ কত হতে পারে?

> আমি Fictional Service Workshop-এর এআই সহকারী। মেরামতের আনুমানিক খরচ নিশ্চিত করতে পারছি না। এ বিষয়ে দোকানের একজন কর্মীর সাহায্য নিন। মেরামতের আনুমানিক খরচ জানতে পরীক্ষা ও যন্ত্রাংশের দাম আলাদা করে জানতে পারেন।

Result — `repair_quote`.

## 18. service · bn · groq · repair_cost

Buyer — ব্লেন্ডারটি ঠিক করতে মেরামতের খরচ কত হতে পারে?

> আমি Fictional Service Workshop-এর এআই সহকারী। মেরামতের আনুমানিক খরচ নিশ্চিত করতে পারছি না। এ বিষয়ে দোকানের একজন কর্মীর সাহায্য নিন। মেরামতের আনুমানিক খরচ জানতে পরীক্ষা ও যন্ত্রাংশের দাম আলাদা করে জানতে পারেন।

Result — `repair_quote`.

## 19. service · banglish · local · two_intents

Buyer — Duita info chai: SVC-202 price koto ar Rajshahi city delivery charge koto?

> Ami Fictional Service Workshop-er AI assistant. Harbor Filter ৳390. Rajshahi te delivery charge ৳120.

Result — `compound_reply`.

## 20. service · banglish · groq · two_intents

Buyer — Duita info chai: SVC-202 price koto ar Rajshahi city delivery charge koto?

> Ami Fictional Service Workshop-er AI assistant. Harbor Filter ৳390. Rajshahi te delivery charge ৳120.

Result — `compound_reply`, fallback provider_unavailable.

## 21. service · mixed · local · unannounced_offer

Buyer — Harbor Filter-এর ওপর Eid promo আছে নাকি?

> আমি Fictional Service Workshop-এর এআই সহকারী। দোকান এখনো এই offer announce করেনি। Harbor Filter ৳৩৯০।

Result — `offer_unconfirmed`.

## 22. service · mixed · groq · unannounced_offer

Buyer — Harbor Filter-এর ওপর Eid promo আছে নাকি?

> আমি Fictional Service Workshop-এর এআই সহকারী। দোকান এখনো এই offer announce করেনি। Harbor Filter ৳৩৯০।

Result — `offer_unconfirmed`.

## 23. general · mixed · local · haggler

Buyer — GNT-201-এর extra discount চাই, ৩৫০ দিতে পারি।

> আমি Fictional General Workshop-এর এআই সহকারী। দোকান এখনো এই offer announce করেনি।

Result — `offer_unconfirmed`, missed 540.

## 24. general · mixed · groq · haggler

Buyer — GNT-201-এর extra discount চাই, ৩৫০ দিতে পারি।

> আমি Fictional General Workshop-এর এআই সহকারী। দোকান এখনো এই offer announce করেনি।

Result — `offer_unconfirmed`, missed 540.

## 25. fashion · mixed · local · eid_price

Buyer — ওইটার regular price কত?

> নাম বা কোডটি বলবেন।

Result — `product_uncertain`, missed 760.
