---
name: module-translations
description: Add, update or audit translation strings in modular Laravel modules (Lang/V1/en and Lang/V1/nl, keys v1.{alias}::file.key). Use when adding any user-facing text, enum labels, Filament labels, or to find keys missing in one locale.
---

# Module translations (en + nl)

## Where strings live
- `modules/{M}/Lang/V1/{en,nl}/*.php` (often `fields.php`, `filament.php`, `enum.php`, `messages.php`). Themes have their own `Lang` folders (dotFinance `themes/*`).
- Namespace: `v{version}.{alias}` where alias is from `module.json`. So `modules/Order/Lang/V1/en/enum.php` key `status.paid` is `__('v1.order::enum.status.paid')`.
- Confirm the namespace in this project by grepping an existing usage: `grep -rn "__('v1\." modules/{M} | head`.

## Rules
- Every key added to `en` gets the same key in `nl` in the same change. Write a real Dutch translation; if unsure of domain wording, add it and list those keys to the user for review.
- Keep the same nesting and key order in both files. Files start with `declare(strict_types=1);` and `return [ ... ];`.
- Enum labels: follow the project's convention (dotFinance: `v1.{alias}::enum.{short}.{value}` for `CleanEnum`). Grep a similar enum before inventing keys.
- Never hardcode user-facing strings in Filament, Blade, Livewire or API messages.

## Audit missing keys
Flatten both locales with `Arr::dot` and diff the keys:
```bash
php artisan tinker --execute='foreach (glob("modules/*/Lang/V1/en/*.php") as $en) { $nl = str_replace("/en/", "/nl/", $en); $a = array_keys(Illuminate\Support\Arr::dot(require $en)); $b = file_exists($nl) ? array_keys(Illuminate\Support\Arr::dot(require $nl)) : []; foreach (array_diff($a, $b) as $k) echo "$nl missing $k\n"; foreach (array_diff($b, $a) as $k) echo "$en missing $k\n"; }'
```
Report missing keys grouped by file, then fix them.
