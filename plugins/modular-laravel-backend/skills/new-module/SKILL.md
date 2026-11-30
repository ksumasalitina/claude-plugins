---
name: new-module
description: Scaffold a new nwidart module in a modular Laravel project following the team Template (module.json, composer.json, ServiceProvider with service interface binding, V1 folders, en/nl Lang, registration in modules_statuses.json). Use when the user asks to create/add a new module.
---

# Create a new module

Inputs: module name in StudlyCase (`Invoice`), alias in lowercase (`invoice`), one-line description, main entity name (default = module name).

## 1. Study the project first
- Pick a small, recent business module in this repo as the neighbour (e.g. `ls -t modules`). Mirror its layout rather than inventing one; projects differ slightly (Filament panel folder `Admin` / `Manager` / `Company`, presence of `Config/`, `Routes/API/V1`).
- Check `modules_statuses.json` and `composer.json` (`extra.merge-plugin.include` usually covers `modules/*/composer.json`).
- Check how the neighbour's `module.json` sets `priority` and `files`.

## 2. Create the skeleton
```
modules/{Name}/
├── composer.json                      # "name": "{vendor}/{alias}-module" (vendor as in the existing modules), psr-4 "Modules\\{Name}\\": ""
├── module.json                        # id, name, alias, description, priority, providers[], files[]
├── Providers/{Name}ServiceProvider.php
├── Contracts/V1/Services/{Name}ServiceInterface.php
├── Services/V1/{Name}Service.php
├── Entities/V1/{Entity}/{Entity}.php, {Entity}Fields.php, {Entity}Relations.php
├── Database/Migrations/V1/
├── Database/Factories/V1/{Entity}Factory/{Entity}Factory.php
├── Database/Seeders/{Name}DatabaseSeeder.php
├── Lang/V1/en/{fields,filament}.php  and  Lang/V1/nl/{fields,filament}.php
├── Policies/{Entity}Policy.php        # only if the neighbour module has one
├── Helpers/V1/helpers.php             # only if listed in module.json "files"
└── Routes/api.php                     # only if the module exposes API
```
Rules for every PHP file: `<?php`, blank line, `declare(strict_types=1);`, namespace `Modules\{Name}\...`.

ServiceProvider (same shape as `Template/Providers/TemplateServiceProvider.php`):
```php
class {Name}ServiceProvider extends ServiceProvider
{
    public function boot(): void
    {
        $this->registerServices();
        $this->registerObservers();
    }

    public function registerServices(): void
    {
        $this->app->bind({Name}ServiceInterface::class, {Name}Service::class);
    }

    private function registerObservers(): void
    {
    }
}
```
Entity files: model `extends Modules\Base\Entities\V1\BaseModel`, `use HasFactory; use {Entity}Relations;`, `factory()` returning the V1 factory. The Fields enum is a backed string enum with `use WithModelInfo;` (`Modules\Support\Traits\V1\WithModelInfo\WithModelInfo`). Add columns with the `module-entity` skill.

Lang files return arrays; keep en and nl keys identical (nl may start as English text marked `// TODO nl`; tell the user).

## 3. Register and load
1. Add `"{Name}": true` to `modules_statuses.json` (keep its key order style).
2. `composer dump-autoload` (via Sail if containers run).
3. Check it loads: `php artisan module:list | grep {Name}` and `php artisan about` without errors.

## 4. Finish
List the created files. Suggest next steps: `module-entity` for columns and migration, `filament-resource` for admin UI, `module-tests` for tests.
