// Bump BUILD on every deploy. The service worker caches by it, and a stale
// cached version is the classic failure mode of GitHub Pages hosting.
export const BUILD = '2026.12.12.2';

// Since 12 Dec 2026 SameDay lives in the Hangr database (project hangr-ops), in its
// own section called "sameday". Office logins are Hangr logins with the
// authenticator code; drivers and plant staff still use name + PIN.
export const SUPABASE_URL = 'https://pswvmkrtnantiwjoexyq.supabase.co';
export const DB_SCHEMA = 'sameday';
// Sent on every database call so it reads and writes the sameday section.
export const PROFILE = { 'Accept-Profile': DB_SCHEMA, 'Content-Profile': DB_SCHEMA };

// Publishable key. This is PUBLIC by design and safe in a public repo — anon
// holds no table privileges at all, and every driver action goes through a
// SECURITY DEFINER function that checks a session token first.
// The service_role key must NEVER appear in this file.
export const SUPABASE_KEY = 'sb_publishable_ssdzvsceXUe5nQOIWiTUTA_Gs8QfWdL';

// Which business this deployment serves. Dr Drapes or Wheelie would be a
// different slug against the same database, not a fork.
export const BUSINESS_SLUG = 'mdc';
