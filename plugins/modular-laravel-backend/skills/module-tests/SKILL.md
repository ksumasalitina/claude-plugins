---
name: module-tests
description: Set up and write tests for modular Laravel modules (modules/{M}/Tests) and make sure phpunit.xml has the Modules testsuite that the plugin's Stop hook runs. Use when adding tests, when the Stop hook says the Modules testsuite is missing, or when asked to cover a module.
---

# Module tests

The plugin's Stop hook runs `php artisan test` for touched `modules/{M}/Tests` (suite `Modules`) at the end of each turn and blocks on failure. This skill makes a repo ready for that, and writes the tests.

## 1. Make sure the suite exists
In `phpunit.xml`, inside `<testsuites>`, there must be:
```xml
<testsuite name="Modules">
    <directory>modules/*/Tests</directory>
</testsuite>
```
(This is how hestiva-v3 and lailaps already do it.) If missing, add it and tell the user.

Also check:
- A base test case exists, e.g. `modules/Base/Tests/BaseTestCase.php` + `CreatesApplication.php` (lailaps, hestiva-v3). If the project has no working base (dotFinance's only test references a missing `Tests\TestCase`), create `modules/Base/Tests/BaseTestCase.php` extending `Illuminate\Foundation\Testing\TestCase` with `CreatesApplication`, copied from lailaps, and confirm with the user.
- Testing DB: `phpunit.xml` `<env name="DB_CONNECTION" .../>`. Do not open `.env*` files; if the DB setup is unclear, ask.
- Framework: Pest if `pestphp/pest` is in `composer.json` (then `tests/Pest.php` or `uses(BaseTestCase::class)` per file), otherwise PHPUnit classes. Do not add Pest to a PHPUnit project without asking (no new dependencies without approval).

## 2. Write tests
Delegate to the `test-writer` agent for anything bigger than a couple of tests. Conventions:
- `modules/{M}/Tests/Feature/...` for HTTP/API, Filament, jobs; `modules/{M}/Tests/Unit/...` for services, formulas, enums.
- Pest style used in the team:
```php
<?php

declare(strict_types=1);

use Modules\Base\Tests\BaseTestCase;
use function Pest\Laravel\getJson;

uses(BaseTestCase::class);

beforeEach(function (): void {
    $this->service = Mockery::mock(FooServiceInterface::class);
    $this->app->instance(FooServiceInterface::class, $this->service);
});

it('returns ...', function (): void {
    $this->service->shouldReceive('find')->once()->andReturn([...]);
    getJson('/api/v1/foo')->assertOk()->assertJsonPath('success', true);
});
```
- Mock dependencies via their `Contracts/V1/Services` interfaces; use module factories; reference columns via `{Entity}Fields`.

## 3. Run
`./vendor/bin/sail artisan test modules/{M}/Tests` (or `php artisan test ...` without Sail), then `--testsuite=Modules` once before finishing.
