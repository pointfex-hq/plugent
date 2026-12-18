import { formatInTimeZone, zonedTimeToUtc } from 'date-fns-tz';

const privatePattern =
  /[\w.+-]+@[\w.-]+\.[a-z]{2,}|(?:\+?880|0)1[3-9][\s\d-]{8,}|(?:trx|transaction)\s*(?:id|number)|password|private|supplier|wholesale|cost price|margin|সরবরাহকারী|পাইকারি|ব্যক্তিগত|পাসওয়ার্ড/i;
const cataloguePattern =
  /৳|\b(?:price|stock|availability|bdt|tk|dam|daam)\b|দাম|মূল্য|স্টক|মজুদ/i;
const offerPattern = /\boffer\b|\bdiscount\b|\bsale ends\b|অফার|ছাড়|ছাড়/i;
const deadlinePattern =
  /\d{1,4}[-/.]\d{1,2}[-/.]\d{1,4}|\b(?:until|through|expires?|ending|ends?|today\s+only|this\s+week(?:end)?|valid\s+(?:to|till)|till)\b(?!\s+\d{1,2}(?::\d{2}|\s*[ap]m)\b)|(?<!\d:\d\d\s)পর্যন্ত|মেয়াদ|মেয়াদ|শুধু\s*আজ|শেষ\s*তারিখ/i;
const numericPattern =
  /([0-9০-৯]+(?:[-/.,][0-9০-৯]+)*|(?:আগামী\s*)?(?:শুক্রবার|শনিবার|রবিবার|সোমবার|মঙ্গলবার|বুধবার|বৃহস্পতিবার)|\b(?:next\s+)?(?:monday|tuesday|wednesday|thursday|friday|saturday|sunday)\b|একশ|দুইশ|তিনশ|চারশ|পাঁচশ|সাতশ|হাজার)/iu;

export const knowledgeKinds = ['faq', 'policy', 'hours', 'delivery', 'other'];

export const highlightKnowledge = line => line.split(numericPattern);

export function reviewFlags(text) {
  return {
    likelyPrivate: privatePattern.test(
      text.replace(/[০-৯]/g, digit => '০১২৩৪৫৬৭৮৯'.indexOf(digit))
    ),
    catalogueClaim: cataloguePattern.test(text),
    timedOffer:
      offerPattern.test(text) ||
      deadlinePattern.test(
        text
          .normalize('NFKC')
          .replace(/[০-৯]/g, digit => '০১২৩৪৫৬৭৮৯'.indexOf(digit))
      ),
  };
}

export function proposeKnowledge(text) {
  return text
    .split(/\r?\n/)
    .map((original, index) => ({ original: original.trim(), index }))
    .filter(row => row.original)
    .map(({ original, index }) => {
      const separator = original.indexOf(':');
      const title = separator > 0 ? original.slice(0, separator) : original;
      const body =
        separator > 0 ? original.slice(separator + 1).trim() : original;
      const flags = reviewFlags(original);
      return {
        index,
        original,
        title: title.slice(0, 200),
        body,
        private_entry: flags.likelyPrivate,
        timed_offer: flags.timedOffer,
        expires_at: '',
        category: '',
        catalogue_item_id: null,
      };
    });
}

export function shopTime(value, zone) {
  return value
    ? formatInTimeZone(new Date(value), zone, "yyyy-MM-dd'T'HH:mm")
    : '';
}

function instant(value, zone) {
  if (!value) return null;
  const utc = zonedTimeToUtc(value, zone).toISOString();
  if (shopTime(utc, zone) !== value.slice(0, 16))
    throw new Error('Invalid local time');
  return utc;
}

export function knowledgeFields(entry, zone = 'Asia/Dhaka') {
  const payload = { ...entry };
  delete payload.publication_status;
  delete payload.lost_variant;
  delete payload.assistant_eligible;
  const aliases =
    typeof entry.aliases === 'string'
      ? entry.aliases
          .split(',')
          .map(value => value.trim())
          .filter(Boolean)
      : entry.aliases;
  return {
    ...payload,
    ...(aliases === undefined ? {} : { aliases }),
    ...('starts_at' in entry
      ? { starts_at: instant(entry.starts_at, zone) }
      : {}),
    expires_at: instant(entry.expires_at, zone),
    category: entry.category?.trim() || null,
    catalogue_item_id: Number(entry.catalogue_item_id) || null,
  };
}

export function catalogueConflict(text, item) {
  if (!item) return false;
  const normalized = text.replace(/[০-৯]/g, digit =>
    '০১২৩৪৫৬৭৮৯'.indexOf(digit)
  );
  const price = normalized.match(
    /(?:\bprice\b|দাম|মূল্য)\s*(?:is\s*)?[:=]?\s*(?:৳\s*)?([0-9]+(?:[.][0-9]{1,2})?)/i
  )?.[1];
  const stock = normalized.match(
    /(?:\bstock\b|স্টক|মজুদ)\s*(?:is\s*)?[:=]?\s*([0-9]+)/i
  )?.[1];
  return (
    (price !== undefined &&
      item.price_bdt != null &&
      Number(price) !== Number(item.price_bdt)) ||
    (stock !== undefined &&
      item.stock != null &&
      Number(stock) !== Number(item.stock))
  );
}
