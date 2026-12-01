---
name: module-entity
description: Add a new entity (model + migration + Fields enum + relations + factory) or add/change columns on an existing entity in a modular Laravel project, using the {Entity}Fields enum pattern. Use whenever a table, column, relation or model is added or changed in modules/.
---

# Entities and columns the team way

Every model lives in `modules/{M}/Entities/V1/{Entity}/` with:
- `{Entity}.php` — `extends Modules\Base\Entities\V1\BaseModel` (uses `HasFieldsEnum`), `use HasFactory; use {Entity}Relations;`
- `{Entity}Fields.php` — backed string enum, **values = column names**, `use WithModelInfo;`
- `{Entity}Relations.php` — trait with relation methods (some projects also split `Scopes.php` / `{Entity}Modifiers.php`; follow the neighbour entity).

Before writing, open one existing entity in the same project and copy its exact imports and style. Some projects, for example, also use a `Cast` attribute and `Scopes.php`.

## Fields enum
```php
enum InvoiceFields: string
{
    use WithModelInfo;

    #[Selectable, TableColumn]
    case ID = 'id';

    #[Selectable, Fillable, TableColumn]
    case Amount = 'amount';

    #[Selectable, Fillable]
    case CreatedAt = 'created_at';
}
```
Attributes come from `Modules\Support\Attributes\V1\`: `Selectable` (in default selects), `Fillable` (mass-assignable), `TableColumn` (shown in tables), `Cast` (cast type), `Hidden` (hidden from serialization). Only use the ones that exist in this project's `modules/Support/Attributes/V1/`.

Reference columns only through the enum:
- table name: `InvoiceFields::table()`; model class: `InvoiceFields::model()`
- column name: `InvoiceFields::Amount->attribute()`
- never `'amount'` or `'invoices'` as raw strings in models, migrations, queries, Filament or API resources.

## Migration
New file in `modules/{M}/Database/Migrations/V1/`, named with a timestamp later than the module's latest migration:
```php
return new class extends Migration
{
    public function up(): void
    {
        Schema::create(InvoiceFields::table(), function (Blueprint $table) {
            $table->id();
            $table->foreignId(InvoiceFields::OrderId->attribute())->constrained(OrderFields::table())->cascadeOnDelete();
            $table->decimal(InvoiceFields::Amount->attribute(), 12, 2);
            $table->timestamps();
        });
    }

    public function down(): void
    {
        Schema::dropIfExists(InvoiceFields::table());
    }
};
```
- Adding a column to an existing table = a **new** migration with `Schema::table(...)` and a `down()` that drops it. Never edit a migration that may already have run on staging or production.
- Status/enum columns: default to the module enum `->value`.
- Foreign keys: index them and set `onDelete` explicitly.

## Relations, factory, seeder
- Relations in `{Entity}Relations` with return types (`BelongsTo`, `HasMany`, …), using the other entity's `Fields::model()`.
- Factory in `Database/Factories/V1/{Entity}Factory/{Entity}Factory.php`, keys built from the Fields enum.
- Translations for new fields: add labels to `Lang/V1/en/fields.php` **and** `Lang/V1/nl/fields.php` (see `module-translations`).

## Verify
1. `php -l` each new file (pint runs automatically via hook).
2. Run the migration only on local dev, and only if the user agrees: `./vendor/bin/sail artisan migrate` (never `migrate:fresh` without asking).
3. Quick check in tinker: `{Entity}Fields::model()::query()->first()`.
4. For non-trivial schema changes, run the `migration-reviewer` agent.
