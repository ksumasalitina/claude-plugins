---
name: new-endpoint
description: Add or change a REST API endpoint in a modular Laravel project the team way — route, FormRequest validation, controller on BaseAPIController, API Resource, the ApiResponse JSON envelope and error format, auth/policy, en+nl messages, a Pest feature test and API docs. Use when the developer asks for a new endpoint, route, API, "expose X over the API", or a change to an existing API response.
---

# A new API endpoint, the team way

## 1. Study the project first
Every repo is slightly different (lailaps uses `Http/Controllers/V1/API`, tanaruz-new uses `Http/Conrollers/V1/API/{Entity}` with that typo). **Copy the nearest neighbour, not this file.** Before writing, open:
- An existing API module: `modules/{M}/Routes/api.php` → it `require`s `Routes/API/V1/routes.php`.
- One controller extending `Modules\Base\Http\Controllers\V1\BaseAPIController\BaseAPIController`.
- One request extending `Modules\Base\Http\Requests\V1\Api\BaseApiRequest\BaseApiRequest`.
- One resource extending `Modules\Base\Http\Resources\API\V1\BaseAPIResource`.
- `modules/Support/Traits/V1/ApiResponse/ApiResponse.php` (the response envelope) and `modules/Core/Exceptions/V1/BaseExceptionHandler.php` (what exceptions turn into).
- One feature test under `modules/*/Tests/Feature/API/V1/`.
- `composer.json` for the docs tool (`dedoc/scramble` → docblocks) and auth (`laravel/sanctum`).

## 2. Contract first
Write down, and confirm with the developer if anything is unclear:
- Method + path: `/{prefix}/v1/{resource}` (plural kebab-case nouns), route name `api.v1.{module}.{action}`.
- Who may call it: public (`@unauthenticated`), `auth:sanctum`, or a custom middleware (lailaps `ValidateHestivaToken`). Who may act on *which record* (policy / tenant scope).
- Request fields with rules; response fields; status codes (200, 201, 204, 401, 403, 404, 422).
- Is this a **change** to an existing endpoint? Then it must stay backward compatible: add optional fields, never rename/remove fields or change types/status codes in `V1`. A breaking change means a new route version (`v2`) — ask first.

## 3. Build it (in this order)
1. **Route** in `modules/{M}/Routes/API/V1/routes.php`, inside a `Route::prefix('v1/…')->as('api.v1.….')` group, with the auth middleware on the group. Use named routes only. Add rate limiting (`throttle:…`) for write or auth-like endpoints if neighbours do.
2. **FormRequest** `modules/{M}/Http/Requests/V1/API/{Action}{Entity}Request.php` extends `BaseApiRequest`.
   - `rules()` keys from the Fields enum where it maps to a column: `{Entity}Fields::Name->attribute() => ['required', 'string', 'max:255']`. Use `Rule::exists(OtherFields::table(), …)` / `Rule::unique(...)->ignore(...)`, `Rule::enum(...)`.
   - `authorize()`: `BaseApiRequest` returns `true`; override it (or call `$this->authorize()` / `Gate` in the controller) when the user must own or be allowed to touch the record.
   - lailaps/tanaruz use `spatie/laravel-data`: if neighbours do `use WithData;` + a Data object, follow that.
3. **Service** method in the module's `Services/V1` (bound via `Contracts/V1/Services` in the module ServiceProvider), called through the module helper (`boatService()`) if neighbours use one. Keep business logic and queries out of the controller. Eager-load what the resource prints (`->with([...])`) — no N+1.
4. **Resource** `modules/{M}/Http/Resources/API/V1/{Entity}/{Entity}Resource.php` extends `BaseAPIResource`; keys via `{Entity}Fields::X->attribute()`. Never return a model directly; never expose `Hidden` fields. Relations with `whenLoaded`. Collections: `{Entity}Collection` (pagination via `Support/Http/Resources/API/V1/PaginateCollection` if present).
5. **Controller** `modules/{M}/Http/Controllers/V1/API/{Entity}/{Entity}Controller.php` (match the neighbour folder) extends `BaseAPIController`, thin, typed request in the signature, responds only through the trait:
   - `respondWithResource($resource, message: __('…'))` / `respondWithResourceCollection(...)` → `{"success": true, "message": "…", "result": {...}}`
   - `respondCreated()` (201), `respondNoContent()`, `respondNotFound()`, `respondForbidden()`, `respondError($message, $status)`.
   - Don't wrap everything in `try/catch` that swallows errors: let `ModelNotFoundException`, `ValidationException` and `AuthenticationException` reach `BaseExceptionHandler`, which produces the team error format (`{"success": false, "message": "…", "errors": {...}}` with 401/404/422). Catch only what you can translate into a specific message, and `report($e)` before returning `respondError`.
6. **Messages**: response messages use translation keys (`v1.base::http_message.entity.retrieved` etc.); any new key goes in **both** `Lang/V1/en` and `Lang/V1/nl` (see `module-translations`).
7. **API docs**:
   - Scramble (`dedoc/scramble` in composer.json, a `Scramble` module): a docblock summary line on the action, `@unauthenticated` for public routes; typed FormRequest + Resource are picked up automatically. Check it at `/docs/api`.
   - No docs tool: add the endpoint to the repo's existing API docs (Postman collection, `docs/`, wiki) if there is one, otherwise put the contract from step 2 in the PR description. Don't add a docs package without asking.

## 4. Test it
Pest feature test `modules/{M}/Tests/Feature/API/V1/{Entity}/{Entity}ControllerTest.php`, shaped like the neighbour (`uses(BaseTestCase::class, RefreshDatabase::class)`, factories, `route('api.v1.…')`). Cover at least:
- happy path: status + `assertJsonStructure(['success', 'message', 'result' => [...]])` and key values;
- validation: 422 with `errors.{field}` for each important rule;
- auth: 401 without a token (unless public), 403 for another user's/tenant's record;
- 404 for a missing id;
- side effects (row created, job/event dispatched via `Queue::fake()` / `Event::fake()`).

Run only the new file: `./vendor/bin/sail artisan test modules/{M}/Tests/Feature/API/V1/{Entity}` (or host `php artisan test …`). The Stop hook runs the touched modules' tests and lint again before you finish.

## 5. Finish
- Check `php artisan route:list --path=v1/{resource}` shows the route with the right middleware.
- For a change to an existing endpoint, or anything touching auth, run the `api-reviewer` agent on the diff.
- Report: route(s), request fields, response shape, files created, test results, docs location.
