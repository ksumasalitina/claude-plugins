---
name: filament-resource
description: Create or extend a Filament resource, page or widget inside a module (modules/{M}/Filament/{Panel}/...), auto-discovered by the project's panel, with labels from module translations and columns from the Fields enum. Use for any admin/manager/company panel UI work.
---

# Filament in modules

## 1. Detect the project's setup
- Panel folder name: `ls -d modules/*/Filament/*/ | xargs -n1 basename | sort | uniq -c`. Usual names: `Admin` (hestiva-v3, lailaps), `Manager` (borgplaats, dotcms, tanaruz-new), `Company` + `Manager` (dotFinance). Ask the user which panel when there are several.
- Filament major version: `composer show filament/filament` (v3 vs v4 differ in `Schema`/`Form` APIs). Copy the API from an existing resource in this repo, not from memory.
- Base classes: many projects extend a shared base such as `Modules\Support\Filament\Resources\ProResource\ProResource`. Use it when the neighbour resources do.
- How panels discover modules: the panel provider (search `discoverResources(` in `modules/*/Providers`) — confirm your path is covered.

## 2. Files (follow the neighbour resource exactly)
```
modules/{M}/Filament/{Panel}/Resources/{Entity}Resource.php
modules/{M}/Filament/{Panel}/Resources/{Entity}Resource/Pages/List{Entities}.php, Create…, Edit…
modules/{M}/Filament/{Panel}/Resources/{Entity}Resource/Schema/{Entity}Schema.php   # when the project splits schemas
```
- `getModel()` returns `{Entity}Fields::model()`.
- Form fields and table columns use `{Entity}Fields::X->attribute()` as names.
- Labels, navigation group and icon come from translations, e.g. `__('v1.{alias}::filament.{panel}.{entity}.label.plural')`, matching the `Lang/V1/{en,nl}/filament.php` structure:
```php
'manager' => [
    '{entity}' => [
        'navigation' => ['icon' => 'heroicon-o-cube', 'group' => '...'],
        'label'      => ['singular' => '...', 'plural' => '...'],
    ],
],
```
- Eager-load relations shown in tables (`modifyQueryUsing(fn ($q) => $q->with([...]))`) to avoid N+1.
- Respect access: there should be a policy (`Policies/{Entity}Policy.php`) or the project's generated default. With Filament Shield (dotFinance), regenerate permissions when the user agrees.
- Tenant-scoped projects (dotFinance): scope queries by `Context::get('company_id')` like the neighbour resources.

## 3. Verify
- `php artisan route:list | grep -i {entity}` shows the resource routes.
- If the list is empty in the browser: `php artisan filament:clear-cached-components` / `permission:cache-reset` (dotFinance).
- Add both en and nl strings (`module-translations`).
