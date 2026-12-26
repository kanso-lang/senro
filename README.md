# senro

A web framework for kanso: routes and models by convention, checked at compile
time, with Postgres and templates that compile to kanso.

## Using it

An app names senro's modules by repository, the way kanso reads any hako
from GitHub:

```
import "kanso-lang/senro/app"
import "kanso-lang/senro/pg"

derive app/conventions

connected = pg/from_env

app/run "shelf" routes connected derived
```

`derive app/conventions` runs every convention senro has an app follow: the
views, the tables and their models, the routes, the jobs and the data
providers. `app/run` runs the app's migrations, compares the database with
them, and serves.

`kanso install` reads the imports, fetches senro's newest release (its
highest `vX.Y.Z` tag) and writes the version and its commit into
`hako.lock`. `kanso update` moves the lock to a later release when there is
one, and `kanso list` shows what the lock pins.

A release is the version `VERSION` names. When a merge to `main` raises it,
the release workflow tags that commit `vX.Y.Z`.

`examples/guestbook` and `examples/pantry` are whole apps. They import the
modules by relative path because they live in this repository. The pantry
adds, counts, renames and removes things on a shelf without a page reload.

`PRINCIPLES.md` states what senro's design follows.

## Generating an app

senro's command writes an app and its parts, as `rails` does. Put senro's
`bin` directory on your PATH, and then:

```
senro new notebook
cd notebook
kanso install .
npm install && senro js install
senro generate scaffold note title:text pages:int cover:attachment
senro generate scaffold page body:text note:references
senro generate resource reading title:text minutes:int
senro generate controller pages index show
senro generate model tag name:text:uniq
senro generate migration add_rating_to_notes rating:int
senro generate mailer account welcome
senro generate job tidy
senro generate authentication
senro routes
senro migrate
senro server
```

A new app is styled before anyone styles it. Its layout and every view a
generator writes use Bootstrap 5.3's markup: a navbar and a container,
`form-control` and `btn` on forms, a list group on an index.
`stylesheets/application.css` imports Bootstrap and two typefaces, Inter
and Space Grotesk, from the packages `package.json` names, and
`stylesheets/theme.css` sets Bootstrap's variables to the palette of
kanso-lang's site, with a dark half that follows the system. `npm install`
and `senro js install` vendor the packages; the theme is the app's own to
change.

An app made outside senro's own repository imports senro by its name,
`kanso-lang/senro/web`, and `kanso install` fetches the release it pins
into `hako.lock`. One made inside the repository, as `examples/notebook`
is, imports senro by the path up to it. Every file a generator writes or
changes keeps its imports in the order the formatter asks for.

`senro generate` with nothing after it lists the generators. `g` is short
for `generate` and `s` for `server`. `routes` lists every route the app
answers, as `rails routes` does: the verb, the path and the action, with
`open` beside one that asks for no sign-in and `limited` beside one that
counts its calls. It compiles the app and opens no database. `migrate` brings the database up to
the app's migrations, checks the tables against the schema, and stops;
`server` does the same, builds the browser module, and serves. Both run the app, so they read the
same `PG*` variables it does. `KANSO` names the kanso to use when it is not
the one on your PATH.

A generator senro does not ship is a kanso program at
`generators/<name>.kso` or `generators/<name>/main.kso`, in the app or
beside a library the app's entry imports by path: an import of
`../lib/shop/carts` looks in `../lib/shop/generators`. `senro generate
<name> <word>...` runs it in the app's directory with the words as its
arguments, and `senro generate` lists it with where it was found. senro's
own generators are looked for first, so one from outside cannot take the
place of `scaffold`.

The generators also run from senro's own directory with the app's path
given, as `kanso run generate -- scaffold apps/notebook note title:text`,
which is how senro's specs run them.

`controller` takes a plural name and the actions it should have, each one
of the seven the routing convention places (`index`, `show`, `new`,
`create`, `edit`, `update`, `destroy`). It writes a module with those
actions and no model behind them, and a view for each that shows a page.
An action that writes answers with a redirect, to be filled in.

`new` writes an entry, a home page, a layout and an empty `migrations`
directory. The entry connects to the Postgres that `PGHOST`, `PGPORT`,
`PGUSER`, `PGDATABASE` and `PGPASSWORD` name, runs the app's migrations, and
serves on the port `PORT` names, 3000 when it is unset. A worker runs beside
the server for the app's jobs once it has one, and another sends its mail
once it has a mailer.

`new` also writes `browser.kso`, the app's browser module, which draws its
pages in the browser from the views kata wrote. `senro server` builds it
into `public/senro/` with `browser/build.sh` before it starts the app, and
the server then answers a page a browser opens with the layout and the
page's bytes, for the module to draw (kanso#2521). The build needs a kanso
built where clang, wasm-ld and wasi-libc are; where it fails, `senro
server` says so and the server draws every page itself. A component whose
actions run in the browser is listed in the module's brackets.

`new` also writes the app's two error pages, as plain HTML, since they have
nothing to interpolate: `views/not_found.html` and `views/server_error.html`.
The entry names them, and the server answers with them inside the layout
(`spec/serve/error_pages`):

```
not_found_page = (req -> views/answer req 404 "Not found" views/not_found)
went_wrong = "Something went wrong"
failed_page = (req -> views/answer req 500 went_wrong views/server_error)
error_paged = web/error_pages routes not_found_page failed_page
```

A path no route matches, and an action that answers `http/not_found`, get
`not_found_page`, and an action that fails gets `failed_page`, with the reason
on standard error. Only those plain answers are replaced: an action that
draws its own 404 page, or answers JSON, is left alone, and so is a request
that asked for something other than a page. If an error page cannot be drawn,
the plain answer goes out (`spec/serve/error_page_fails`).

`job` writes `tidy_job.kso` and adds its import to the entry. A module named
`<name>_job` is the job `<name>`, and its `perform db args` is the work.
Nothing lists the jobs: the entry's `derive app/conventions` finds each by
its module's name. An action queues one with `jobs/perform_later db "tidy"
args`, where `args` is a map of strings, and a name that is no job is
refused while the app compiles. An app with no jobs starts no worker for
them.

`resource` writes an API over a model, as `rails g scaffold --api` does:
the model and its migration, as `scaffold` writes them, and a module of
five actions that answer JSON, with no views and no forms. `create` and
`update` read a posted form or a JSON object (`web/input`), and take only
the fields the resource names. An update changes the fields a request
sends and leaves the rest; a row that breaks a rule is answered 422 with
the problem of each field. Its fields are text and int: a file or a nested
resource is `scaffold`'s to write.

`model` takes what `scaffold` takes and writes the model alone: `tag.kso`,
the module named for the record, and the migration that makes its table.
The entry gains the module's import.

`mailer` takes a name and its letters and writes `<name>_mailer.kso`, as
Rails' mailer generator does. Each letter is a function, `welcome db to`,
that composes the letter and queues it with `mail/delivered_later`; its
subject is the letter's name in words, and its body is a placeholder to
write over. A module that sends one imports the mailer.

`scaffold` takes a singular name and its fields, each `name:text`,
`name:int`, `name:references` or `name:attachment`, and `:uniq` after the
kind gives the column a unique index, as Rails' generator reads it
(`email:text:uniq`). A field's name is a lowercase letter and
then letters, digits and underscores, at most 24 in all; a resource's name
is spelled the same way, at most 16. It writes two modules, three views and
a spec of the resource (Tests, below).
`note.kso` is the model: the module is named for the record, so the models
derivation declares `note` in it from the table's columns, and it holds the
policies and the rules. `notes.kso` is the resource: seven actions that
list, show, make, change and remove rows, each through the model
(`note/find db id`, `note/create db given`) and with no SQL. The list shows
25 rows a page (`per_page` in the module), read with `note/paged`, and links
the pages before and after it as `?page=2`. The list and the page for one row answer JSON when it is asked
for, as a Rails scaffold's do: `/notes.json` is the page's rows, each as
`note_attributes` gives it, and `/notes/3.json` is one. Each `int` field
gets a rule that the value is a whole number, so a form that says otherwise
is shown again with the problem rather than
refused by Postgres. It writes the migration that makes the table, naming
the fields' columns, as `migrations/<stamp>_create_notes.kso`, and adds both
modules' imports to the
entry, since a derivation reads the modules the entry names. The policies it
writes let anyone write; narrow them before the app is public.

A `references` field nests the resource under another, as Rails' generator
reads it. `page body:text note:references` gives each page a `note_id`
column and a foreign key to `notes` that removes a note's pages with it
(`models/add_foreign_key`). Its actions take the note's id and answer under
/notes/:note_id/pages, and a page is found only under its own note. The
note's resource must be there already, a resource names one parent, and a
reference's name is at most 12 characters.

An `attachment` field is a file, kept as an upload is (see the web module
below) and stored as its key, as Active Storage's `has_one_attached` keeps
one. `cover:attachment` gives the note a `cover` column, a file input in a
form sent as multipart, and a link to the file on the note's page. Changing
the note without choosing a file keeps the one it has.

`authentication` adds accounts, as Rails 8's authentication generator does,
with a sign-up page as Devise's registerable adds. It writes a `users` table
of addresses, each held by one account, and password digests, `user`
(its model), a `credentials` table of passkeys, `registration`
(/registration/new), `session` (signing in at /session/new and out with
DELETE /session), `account` and `address` (the signed-in account's own
page), `resets` (a lost password), `confirmations` and `unlocks`, with
their views. `account_mailer` sends
the signed links the last three follow: a reset link is good for fifteen
minutes, a confirmation or an unlock for a day. An account signs in once
the link mailed at sign-up has confirmed its address, and five wrong
passwords lock it for an hour or until its unlock link is followed. The
controllers read and write through `user` and hold
no SQL; a mailed link writes as the app (`models/as_app`), since nobody is
signed in when it is followed. The entry then serves every route
behind `web/requiring_sign_in`, so an action asks for a sign-in unless its
module lists it in `without_sign_in`. `session.kso` holds `secret`, which
signs sessions: 32 random bytes made when the generator ran, for
development. senro reads it by its name, and no call takes it. A deployed
app sets `SENRO_SECRET`, which the server signs with in its place, so the
real secret stays out of the repository.

A passkey comes first (kanso#2515). The sign-up page asks for an address
and makes the account with a passkey: senro's page script asks the
device's authenticator for a new key, `passkeys/registered` checks what it
answers, and the account is made with the key kept in `credentials`
(`credential`, its model). The sign-in page is one form: an address and a
password, and a button that signs in with a passkey in one press, since the
key lives on the authenticator and names its account. Its address field is
marked `autocomplete="username webauthn"`, so a browser that can offers the
visitor's saved passkeys in that field's autofill (conditional mediation),
and choosing one signs in with no button pressed (senro#179).
Each page makes a challenge with `passkeys/challenge` and keeps it in the
session for the answer to match. WebAuthn takes the app's origin from
`SENRO_URL` or, without it, the request's host, and it takes a host name
and not an address, so an app tried on its own machine is visited at
localhost. A passkey account still confirms its address before it signs
in, and a wrong password does not lock it out of its passkey.

Signing up with a password is the fallback, behind "Use a password
instead" (`?with=password`), and nobody chooses one. Signing up that way asks for an
address, and the app chooses the password:
`passwords/chosen` gives three words from the EFF's large list, one
capitalized, joined by two symbols, with a two-digit number after one of
them, about 54 bits. The page that answers shows it in a form, with the
address in a read-only `autocomplete="username"` field and the password in
a read-only `autocomplete="new-password"` one, and a Save password button.
The form is marked `data-native`, so the page script leaves it alone and
the browser sends it itself, which is the submission a password manager
offers to save. Until it is sent the session holds only the password's
digest, and the account takes the password when the form sends back the
one the app chose; any other value is refused (senro#180). A reset link
opens a page with one button, so a mail scanner that follows links changes
nothing, and the button shows a new password the same way. The account
page's new password works alike, and in both the old password signs in
until the new one is saved (kanso#2515).

The sign-in it writes locks an account after five wrong passwords in a row,
for an hour, as Devise's lockable does. A locked account answers a wrong
password as it always does, and tells only the holder of the right one that
it is locked. A right password ends the run of wrong ones, and each sign-in
is counted and stamped with its time and address, as Devise's trackable
does. `locks_after` and `locked_minutes` in `session.kso` set the two
numbers, and the `users` migration holds the columns (`accounts/columns`).

Sign-up and the reset form each send a letter, so they are where a program
making accounts by the thousand does harm. Each lets one client in ten
times an hour and every client together a hundred times a day
(`rate_limits` and `everyone_limits`). The sign-up form holds a field a
person never sees, `website`; a program that fills every field fills it,
and is answered as if its account were made, with nothing made and nothing
mailed. With Cloudflare Turnstile's keys set, both forms also show its
widget, and an answer Cloudflare does not take for a person's is asked
again (`bots`). An account nobody confirms is removed a day after the last
link to confirm it was mailed, with its passkeys (`unconfirmed_job`), so
an address someone else signed up with is free again for the person who
holds it. `unconfirmed_job/mailed` sends every such link, at sign-up and at
a sign-in before the address is confirmed. It keeps the moment in
`users.confirmation_sent_at`, as Devise's confirmable does, and queues the
removal with the same moment, so a job an earlier link queued leaves the
account to the newest one. An app made before senro 0.9.0 adds the column
with a migration and takes the new `unconfirmed_job`, `registration` and
`session`.

A session names its account by id, and `web/viewer` answers that id, so an
account's address can change without ending a sign-in or orphaning what
the account owns (kanso#2523). The account page (`account`, /account)
lists the passkeys, adds one from this device and removes one, asks for a
new password, and asks for a new address, as Devise's reconfirmable does.
`address` (PATCH /address) keeps the new address in
`users.unconfirmed_email` and mails a link to it. The account signs in with
its old address until the link is followed, so a mistyped address locks
nobody out; `confirmations` then makes the new address the account's. The
link is bound to both addresses, so it works once, and not at all once
another address is asked for. An app made before senro 0.8.0 adds the
column with a migration and takes the new `session`, `account`,
`credentials`, `confirmations`, `address` and `account_mailer`, and its
open sessions, which named the address, end once.

The files are copied from `generate/authentication`, which
holds them as an app two directories below senro would.

Each generator prints the files it writes and changes. A file that is there
already stops it before it writes anything, and so does a name or field it
cannot read. `examples/notebook` is the app the four commands above write
when they are given that path. The specs write it again and compare the two.

### Tests

```
senro test                  every spec in the app
senro test notes_test.kso   one file
```

An app's tests are specs beside its modules, in `<name>_test.kso` files,
written with kanso's `std/spec` and `std/expect`. `scaffold` and `resource`
write one for what they make, and `authentication` writes one of signing
in. This is what `scaffold` wrote for the notebook's notes, in part:

```
test_notes = describe "notes" [
  around (visit/within routes connected)
  it "are listed" listed
  it "are made from the form and shown" made
  it "are gone once removed" removed
]

fn made v
  sent = visit/post v "/notes" given/note
  page = visit/followed sent
  expect page.body . to (contain "milk")
```

An example is handed a visit. `visit/get`, `visit/post`, `visit/patch` and
`visit/remove` ask the app for a path through the route table it serves,
with no server and no socket, and the visit keeps the cookies the app sets,
so an example that signs in is signed in for what it asks next.
`visit/within routes connected` is the hook that gives every example a
visit of its own inside a transaction, rolled back when the example has
answered, as a Rails test's is. `routes` and `connected` are names the
app's entry binds, which a test file beside the entry reads; `signed` is
the same routes behind the sign-in. `given.kso` holds a map for each model,
what a form sends to make one, and each generator adds its own.

`senro test` runs against a database of its own, the app's with `_test`
after its name. It makes that database when the server has none by the
name and brings it up to the migrations before it runs anything.

### Migrations

An app keeps its migrations one to a file, in `migrations`, as Rails keeps
them in `db/migrate`. A file is named `<stamp>_<name>.kso`, where the stamp
is the moment it was written as fourteen digits of UTC, and it holds one pub
constant, `<name>`: a change, or a list of changes.

```
import "../../senro/models"

pub add_rating_to_notes = [
  (models/add_column "notes" (models/column "rating" "integer"))
]
```

The migrations run in the order of the files' names, so the stamps decide the
order and every machine builds the same schema from the same files. Each is
recorded in `senro_migrations` under its stamp when it has run, so a branch
that brings in an older migration still gets it run. The files share one
module, so a name a file keeps to itself, such as a table's columns, is
spelled so no other file uses it. A file whose name is not its stamp and its
constant's name is refused when the app compiles, and so is a second file with
a stamp another has.

`senro generate migration <name> <field>...` writes one, stamped with now, and
reads what to write from the name, as Rails' generator does:

- `create_tags name:text` makes a table, as `scaffold` does: the fields'
  columns, beside the id and timestamps `create_table` supplies.
- `add_rating_to_notes rating:int` adds a column for each field, with a
  foreign key for a `references` field and an index for a `:uniq` one.
- `remove_rating_from_notes rating` drops each column named.
- `rename_title_to_heading_in_notes` renames one column.

Any other name makes a migration with no changes in it and a comment listing
the calls it can hold. A migration's name is lowercase words joined by
underscores, at most 48 characters. Two written in the same second take that
second and the next, so they keep their order.

The schema the app is compiled against is folded from the same files, so a
migration that renames a column the app reads is a compile error at the read
until the app is changed with it.

## JavaScript

An app reaches a JavaScript library, a chart or a map, through the page
(kanso#2284). Its kanso code renders an element with data attributes, and a
module of the app's own reads them and drives the library. The language has
no call into JavaScript, so a component stays a function from its state to
HTML and runs on every engine.

The app's modules live in `javascript/`, and `javascript/application.js` is
the entry. A package is imported by name, and one of the app's modules by its
path without `.js`, a directory's name standing for its `index.js`:

```js
import { BarChart } from "chartist";
import "chart";                     // javascript/chart.js
```

senro manages the packages as jspm-rails manages a Rails app's. Install
jspm's generator beside the app once, then trace:

```
npm install --save-dev @jspm/generator
senro js install
```

```
      traced  javascript/application.js
    vendored  2 modules and 2 stylesheets from ga.jspm.io
      copied  3 files jspm.io lacks from node_modules
       wrote  importmap.json
```

`senro js install` traces the entry, and every other module in
`javascript/`, with the generator. It downloads each module the trace reaches
from jspm.io, with its source map, into `vendor/javascript/`, and writes the
import map and the modules a page needs at once to `importmap.json`. Commit
both. senro's page script carries the map to the browser and loads the entry,
so the layout needs no other tag, and a deployed app needs no Node and no
jspm.io. A vendored module is served to be kept for a year, since its path
names its version; one of the app's own is checked on each page load, like the
browser modules.

`importmap.json` is jspm's lockfile: an install keeps every version it already
holds. A package npm installed at the top of `package-lock.json` takes the
version npm chose instead, so a Dependabot bump reaches the map at the next
install. To move a package installed only through jspm, delete its entries
from the map and install again. When npm holds a second version of a package
that a dependent asked for, the map can hold only one, so the install uses
the top-level version everywhere and prints a `warn` line naming the package
and both versions.

A package's stylesheet is imported by name from one of the app's own, which
live in `stylesheets/` and are served at `/stylesheets/`:

```css
/* stylesheets/application.css */
@import "chartist/dist/index.css";
```

The install downloads each stylesheet so named, with its source map and the
fonts and images it points at, and records where it came from under the
map's `stylesheets`. jspm.io does not serve a package's fonts, so a font
it lacks is copied from the package npm installed: `npm install
@fontsource-variable/inter` and an `@import` of its `index.css` is all a
webfont needs. senro rewrites the import to the vendored copy as it
serves the app's stylesheet, since a browser reads only a URL there. A
package's stylesheet takes the version npm installed, or else the version
its JavaScript has in the map, so `chartist`'s stylesheet and its module
match; one that neither names is refused with the `npm install` to run.
The layout links `/stylesheets/application.css` as it links any stylesheet.

`senro js check` traces and downloads again and writes nothing. It fails when
an install would change `importmap.json`, or when a file under
`vendor/javascript/` is missing, differs from what jspm.io serves, or is no
longer reached. Run it in CI, and a hand edit to vendored code cannot land.
A module of the app's that has a package's name is refused, since an import
of that name could mean either.

senro's page script morphs each new page into the live one, which would
redraw a library's element from the server's HTML. An element marked
`data-owned-by` keeps its children through the morph, and its attributes are
kept current, so the library's module hears of new data by watching them. An
element that comes to be owned, or changes owner, is replaced whole, so
nothing of the element that stood there before stays inside it.
The pantry's chart is the example: `views/shelf.kata` writes

```
.chart data-owned-by="chart" data-names=names data-counts=counts
```

and `javascript/chart.js` draws a Chartist bar chart into each such element,
and draws it again when a `MutationObserver` sees `data-counts` change.

The way back is an event. A library's module dispatches one on an element
inside a component, `el.dispatchEvent(new CustomEvent("picked", { bubbles:
true, detail: id }))`, and the component's template binds it as it binds a
click, `on-picked=chose`. An action that names a parameter `value` is
handed the event's `detail` as text (kata/README.md, Components).

## What is here

- `app`: how an app starts. `derive app/conventions` runs every convention
  below at once (`kata/views`, `models/tables`, `routes/rest`,
  `jobs/performers` and `data/providers`) and declares `derived`, what the
  derivations read that `run` needs: the schema, the jobs, the migrations
  and whether the app has a mailer. `app/run name routes connected derived`
  runs the migrations under `name`, compares the database's schema with
  theirs, closes that session, and serves `routes` on `PORT`, 3000 when it
  is unset, with a worker for the app's jobs and one for its mail when it
  has them. Each convention is also a derivation of its own, for a program
  that wants one.
- `visit`: a visitor for an app's tests. A visit asks the app for pages with
  no server, keeps its cookies between requests, and holds the last answer's
  status, headers and body. `visit/within` is the `around` hook that wraps an
  example in a transaction and rolls it back; `visit/to` is the same for one
  function.
- `names`: how senro names an app's parts, kept apart from the server so a
  program that only draws pages can read it. `names/plural` makes a model's
  table, `names/action_path` the path an action answers, and
  `names/blob_path` where a stored file is served. kata spells a template's
  links with it.
- `routes`: the REST convention, run as a derivation while the app compiles.
  A pub function in one of the app's modules is an action, and its module
  and its name place it: `posts/index` answers GET /posts, `posts/show` GET
  /posts/:id. Any other pub function is refused where it is declared, and
  two routes that can answer the same request are refused at the later one.
  `routes/path_to "posts/index"` and `routes/path_to "posts/show" 3` name a
  route by its action, with the ids its path takes. A name that is no route,
  the wrong number of ids, or a name not written out as a string is refused
  at the call. A template names its links the same way. A module whose name
  ends in `_mailer` makes the app's mail, as a Rails mailer does: its pub
  functions are called by actions in other modules, and none of them is a
  route. Nor is the `perform` of a module whose name ends in `_job`, which a
  worker calls (see `jobs` below). Business logic the actions share goes in
  `lib/`, as a Rails app keeps its own: a module there is imported by the
  modules that use it and not by the entry, so no convention describes it
  and none of its functions is a route (`spec/runs/lib`). A module whose
  member actions (`show`, `edit`, `update`, `destroy`) take no `id` is a
  singular resource: `profile/show` answers GET /profile, and the module has
  no `index`. A module whose actions each take a parent's id first is nested
  under the parent: `comments/index req db post_id` answers GET
  /posts/:post_id/comments and `comments/show req db post_id id` GET
  /posts/:post_id/comments/:id. Nesting goes one level deep, and an action
  of a nested module that takes no `post_id`, or takes it after `id`, is
  refused. `routes/path_to "comments/show" 3 4` names a nested route with
  the parent's id first. A member action that takes its own `id` and no
  `post_id` is shallow, as Rails' `shallow: true` makes it: `comments/show
  req db id` answers GET /comments/:id, while the list and the form stay
  under the post (`spec/runs/shallow_routes`). An app that must keep old
  URLs declares `pub legacy_route_aliases` in one of its modules, a list of
  calls naming each old path and the action now answering it, as in
  `[(routes/moved "/signbook" entries/index)]`. A route that has gone
  shallow keeps its nested address with an alias from it, as `(routes/moved
  "/posts/:post_id/comments/:id" comments/show)`. The action is code, so the
  compiler checks its name, and its route gives the alias its method. Each
  alias answers with a 308 redirect to its action's route, and an alias that
  names no action, disagrees with it about `:id`, or overlaps another route
  is refused at the call. `web/moved_to` answers where a request
  `web/matched` found is redirected. A module that lets one client call an
  action only so often declares `pub rate_limits`, as in `{ "create":"10 per
  3 minutes" }`, and one that caps every client together declares `pub
  everyone_limits` the same way, as in `{ "create":"100 per day" }`
  (`spec/serve/everyone_limited`). The server counts each client's calls by
  its address, in memory, and answers a call past the limit with 429 Too
  Many Requests before it reaches the action, or with what the module's
  `over_limit req` answers when it writes one. Once it holds more than
  `web/sweep_past` clients it forgets those whose calls have all aged out,
  and `web/remembered` says how many it holds. A limit on no action of its
  module, or one that does not read as a count per a window, is refused at
  the declaration. `web/peer req` answers the client's address. A request
  from this machine came through the proxy in front of the app, as one does
  behind Caddy, so its client is the last address in `x-forwarded-for`;
  otherwise every visitor would be 127.0.0.1 and share one limit
  (`spec/serve/proxied`). A request from elsewhere is its connection's
  address, whatever it claims. The request an action is handed carries the
  app's secret, `session/secret` or `SENRO_SECRET` when the environment sets
  it, and every session function reads it there: `web/session req`,
  `web/viewer req`, `web/kept req r held`. An app that calls one with no
  `secret` in `session.kso` is refused at the call. An app that wraps its
  table in `web/requiring_sign_in routes bound_of` asks every action for a
  visitor who has signed in, except those its module lists in `pub
  without_sign_in`, as Rails 8's generated authentication does. A visitor
  who has not is sent to `/session/new`, the path a GET asked for is kept in
  the session, and `web/return_to req fallback` answers it once the visitor
  has signed in. A sign-in rests on something the account holds, which
  `web/signed_in` is given and keeps an HMAC of in the session; the
  guestbook's is the password's digest. `bound_of db id` reads it at every
  action, open or not, and a sign-in that rested on something else is over,
  so a new password ends every older sign-in, as Devise's does. A `bound_of`
  that answers `web/absent`, for an account that has been removed, ends it
  too. An action that asks for a sign-in sends that visitor to sign in
  again; an open one runs as if nobody had signed in, and its answer tells
  the browser to forget the sign-in. A component's action is answered as the
  page it was posted from, so the table goes through `web/components` first
  and then through `web/requiring_sign_in`, which applies that page's wall
  and its `admits?` to the action. An app whose sign-ins rest on nothing
  passes `web/unbound` and "". A module says who may reach its pages with
  `pub fn admits? action viewer db`, which answers true or false, as a
  Rails controller's `before_action` authorizes its actions. It is asked
  once a request is past the sign-in, with the action's name, the viewer's
  id and the session asking as that viewer, and an action it refuses is
  answered 403 without running. It may read the database to decide. A
  module that defines none admits whoever the sign-in does.

  ```
  pub fn admits? "destroy" viewer _
    viewer == "1"

  pub fn admits? _ _ _
    true
  ```

  The check is the page's, and what the page asks the server for is covered
  by it: a provider's request names its page, and the server asks that
  page's `admits?` once for the request before any provider runs (see
  `data` below). A record's own rules stay with its model, in `create?`,
  `update?`, `destroy?` and `visible?`.
- `models`: the schema, folded at compile time from the app's migrations,
  and the check of each model's fields against its table's columns. Each
  model gets a reader in its own module, `signature_from row`, which builds a
  `signature` from a row a query answered, taking each field from the column
  of the same name, or "" when the row has none. It gets
  `signature_attributes s` too, the record as a map from each field's name to
  its value, as Rails' `attributes` gives one, which `web/json` writes as an
  object; a module that declares the function keeps its own.
  `models/create_table name columns` makes a table with an `id` that is its
  primary key, then the columns named, then `created_at` and `updated_at`,
  as Rails' `create_table` gives with `t.timestamps`: Postgres sets both
  when a row is made, `models/updated` sets `updated_at` on every change,
  and a form's value for either is ignored. A migration names only the
  app's own columns, and one that names `id` or a timestamp is refused. As the app starts, `app/run` runs the migrations the
  database has not yet run, in order, and records each in `senro_migrations` under the app's
  name and its stamp, beside the SQL it ran, as Rails records them in
  `schema_migrations`; two apps can share a database. A program that runs
  them itself writes `models/migrated db app migrations/all`, where
  `migrations/all` is derived from the files in `migrations` (see Migrations
  above). A module that
  is one file, `migrations.kso`, and writes `pub all = [...]` itself is read as
  it is and its changes are recorded by their place in the list, which suits a
  spec or an app of a few lines. A migration runs once. One whose SQL has
  changed since it ran is not run again: senro writes a warning naming it,
  with what ran and what the file now says, and goes on. An edit that
  changed the schema is caught by the comparison below, which refuses to
  serve. A new change is a new migration. Each change does nothing when its work is
  already done, so a database made before migrations were recorded takes the
  list safely the first time. Then `models/compared db schema` reads the live
  tables and answers the session when they agree with the schema, or a
  `models/differs` naming every column whose name, type or nullness differs and every table that
  is missing. Defaults and constraints are not compared, so a key added with
  `models/add_foreign_key table column parent` leaves the schema as it was; it
  makes the column hold a row of `parent` and removes the row with its parent,
  as Rails' `add_foreign_key` with `on_delete: :cascade` does.
  `models/add_unique_index table column` gives the column a unique index, as
  Rails' `add_index` with `unique: true` does. The model then names the
  column as unique, and `models/created` inserts with `on conflict do
  nothing`, so of two requests racing for one value the one that loses
  answers `invalid` with "That is taken." on the field rather than an error.
  `models/updated` asks before it writes, and a change that races another
  for the value meets the index. Given a list of columns,
  `models/add_unique_index "likes" ["user_id" "track_id"]` lets a pair of
  values appear once, so a user likes a track once, and the problem goes on
  the last column, as Rails' `scope` puts it on the attribute it validates.
  A column whose kind says `unique`, and a unique index or constraint in
  `schema.sql`, count the same way.
  `models/repoint table column parent by` moves data rather than the schema:
  a column that named a row of `parent` by its `by` names it by its id from
  then on. Each value that matches a parent row's `by` becomes that row's
  id, written as text, and a value that matches none is left alone. An app
  whose `owner` columns held the owner's address moves them to ids this way,
  once sessions name the viewer by id (kanso#2523):
  `models/repoint "albums" "owner" "users" "email"`. A model's `find` given
  an id that is no whole number, as an old session's address is, finds no
  row.
  An app whose
  migrations need SQL the fold cannot read, such as a trigger, checks in
  `pg_dump --schema-only` output as `schema.sql` beside its entry, and the
  schema is read from its `CREATE TABLE` blocks instead of the migrations.
  The dump is loaded with psql, which reads the lines Postgres's protocol does
  not.
  A model's module may also declare policies, `update?` and `destroy?`,
  each taking the viewer and the row. The derivation describes each model
  with an `id` as a value (`signature_model`), and `models/updated` and
  `models/destroyed` take it, read the row, ask the policy and write only on
  a yes, answering `web/denied` or `web/absent` otherwise. A model with no
  such policy cannot be written this way.

  An action reads and writes through its models by name and writes no SQL.
  The `db` senro hands an action already knows who is signed in: the web
  layer names the viewer on the session (`pg/asked_by`) before an action, a
  server component or a provider sees it, and a session nobody named asks
  as a visitor.

  A module named for a table's rows holds the table's model, as a Rails
  model is named in the singular: `note.kso` is the model of `notes`. When
  the module declares no record of its own name, the derivation declares
  `note` in it with a field for each column. The entry imports the module,
  since a derivation reads the modules the entry names. A module that holds
  one model answers for it, as a Rails model answers its class methods:

  | call | answers |
  |---|---|
  | `note/find db id` | the record, or `web/absent` |
  | `note/find_by db "title" t` | the first record whose field holds the value, or none |
  | `note/all db` | every record, oldest first |
  | `note/newest db` | every record, the one made last first |
  | `note/ordered db "title"` | every record in the order of a column |
  | `note/where db "title" t` | the records whose field holds the value |
  | `note/paged db number per` | one page of the records, oldest first |
  | `note/paged db "author" a number per` | one page of the records whose field holds the value |
  | `note/create db fields` | the record as stored, or `web/invalid` |
  | `note/update db id changes` | the record as changed, or `web/invalid` |
  | `note/destroy db id` | the record as it was |
  | `note/increment db id "views"` | the record after one is added to the column |
  | `like/count_of db "track_id" id` | how many records hold the value in the field |
  | `like/counts_by db "track_id"` | a map from each value the field holds to its count |

  `increment` adds in the statement that answers the record, so of
  several requests that count at once each sees a count of its own
  (`spec/db/counted` runs eight).

  `count_of` and `counts_by` count what a read would show. Postgres counts
  the rows when the model declares no `visible?`, or the app is asking.
  Otherwise senro reads the rows and counts the ones the policy shows, so a
  count never says more than the list would (`spec/db/tallied`). An album's
  page reads `counts_by` once and looks each track up as `likes[track.id]`;
  a track nobody liked is not in the map.

  A read shows only what the viewer's read policy allows. A write asks the
  model's `create?`, `update?` or `destroy?` about the same viewer and
  answers `web/denied` on a no, and `update` and `destroy` answer
  `web/absent` for an id no row has. Any of these calls may answer a
  `pg/failure`, when the database could not be asked or would not do it. The
  typeset `web/refused` covers all of them, so one arm for `f:web/refused`
  that answers `f` hands on whatever went wrong. `web/then w next` does the
  same without a function of its own: it answers `w` when `w` is refused, and
  `next w` when it is not. A field or an order written out in
  the call is checked against the table's columns when the app is checked
  (`spec/errors/order_not_a_column`), and one that arrives in a variable
  is checked before any SQL is sent (`spec/db/asked`,
  `examples/pantry/items.kso`).

  What the app does on its own account it does as the app:
  `account/update (models/as_app db) id { "failures":"0" }` asks no policy.
  It is for a write no viewer is behind, as when a sign-in counts a wrong
  password or a reset link sets a digest, and it keeps those columns out of
  the policy that says what a holder may change. The id comes from a token
  the app checked or a record it looked up, and the changes are written out
  at the call, never taken from a form.

  A module that declares a function of one of these names keeps its own,
  and a module with two models gets none, since a bare `find` would not say
  which.

  Underneath, `models/found viewer db model id`
  reads a record by its id, or answers `web/absent` when there is no such row or
  the viewer may not see it, and `models/where viewer db model field value`
  answers the records whose field holds the value, oldest first, that the
  viewer may see: a post's comments are `models/where viewer db
  comment/comment_model "post_id" id`. A foreign key the migrations add
  writes a reader for the app, once in each direction, as Rails' `has_many`
  and `belongs_to` do. Each takes the session, which carries the viewer, and
  is named for the key's column without its `_id`. `pages.note_id` holding a
  row of `notes` gives `page/of_note db note`, the pages of a note the viewer
  may see, and `note/of_page db page`, the note a page belongs to.
  `notes.author_id` holding a row of `writers` gives `note/of_author db
  writer` and `writer/author_of_note db note`: the parent's reader names the
  column when the column is not named for the parent, so two keys to one
  table read apart. A key column with a unique index holds at most one row
  per parent, as Rails' `has_one`, and `cover/of_note db note` answers that
  cover or none. Each reader lives in the module whose rows it answers and
  reads the other record's field by name, so neither module imports the
  other. A module that declares a function of the same name keeps its own,
  as does one that declares a pub function or record named as the parameter
  (`note`, `page`). A schema read from `schema.sql` takes its keys from the
  dump's `FOREIGN KEY ... REFERENCES` constraints.

  So a relationship's name comes from its column and its model from the
  migration, and nothing repeats either. What a key cannot say goes in a
  model module's `associations`, a list of calls:

  ```
  # post.kso
  pub associations = [
    (models/legacy_foreign_key "owner" "owner_ref" "users")
    (models/through "taggings")
  ]
  ```

  `models/through "taggings"` reaches across a table that joins two others.
  `taggings` holds a `post_id` and a `tag_id`, so `post/of_tag db tag`
  answers the posts of a tag that the viewer may see, each once, and the same
  line in `tag.kso` gives `tag/of_post db post`. The joining table needs no
  model.

  `models/legacy_foreign_key name column parent` is for a database senro did
  not design. It names the row a column holds when the column is not called
  `<name>_id`, or when the database has no foreign key for it, and gives the
  same readers: `post/of_owner db user` and `user/owner_of_post db post`. A
  foreign key on a column that is not `<name>_id` is refused without one
  (`spec/errors/foreign_key_not_named_for_its_row`), and so is a declaration
  the convention makes unnecessary.

  `models/paged db sql params number
  per` reads one page of a query, as Pagy does: its rows, its number, and
  whether another follows, which it learns by asking for one row more than
  the page shows. `models/page_number` reads the page a query string names,
  so `/notes?page=2` is `models/page_number (web/value (web/query req)
  "page")`, and anything but a whole number of at least 1 is page 1. A field
  written out is checked
  against the model's columns while the app compiles. A model's column names are a
  constant of its module, `signature_columns`, which the model value and the
  module's own SQL both read, so a column a migration adds reaches every
  query with no edit. A model's module may declare
  `visible?` too, and `models/shown viewer model rows` keeps the records a
  query answered that the viewer may see. Without a `visible?` every row
  shows: a missing read policy can show a row but never change one, so reads
  default open where writes default closed. A record is made with
  `models/created viewer db model fields`, which reads the fields (a
  posted form, say) into a record, asks the `create?` policy, checks the
  module's `problems`, and inserts only when both pass; `models/updated`
  checks `problems` too, on the record as the change leaves it.
  `problems` takes the record and answers `models/problems` of a list of
  `models/rule field broken message`. `models/whole_number field value` is
  the rule that a value is one an `integer` column takes, which
  `models/integer? value` answers: digits with or without a sign, inside the
  column's range. `models/present field value` is the rule that a value is
  filled in, as Rails' `presence: true` reads one, and spaces alone are
  blank; `models/at_most field n value` and `models/at_least field n value`
  bound its length in characters, as `length: { maximum:, minimum: }` does.
  `models/one_of field choices value` is the rule that a value is one of a
  list, as `inclusion: { in: }` reads one, compared whole.
  `models/email_address field value` is the rule that a value is shaped like
  an email address: one @, something on each side of it, and no spaces.
  A record that breaks a rule comes back as
  `web/invalid`, holding each broken field's message and the record as
  given, so the action can show the form again with both.
- `pg`: a Postgres client written in kanso, speaking the wire protocol over a
  socket, with SCRAM-SHA-256 login and parameterized queries.
  `pg/connect_tls` asks the server for TLS inside the connection, as Postgres
  expects, and checks its certificate against the machine's trusted roots
  (`SSL_CERT_FILE` names others). `pg/from_env` connects as libpq would,
  from `PGHOST`, `PGPORT`, `PGUSER`, `PGDATABASE` and `PGPASSWORD`, with
  libpq's defaults for any that are unset. Every session sends `PGOPTIONS`
  as libpq does, so a host sets what the sessions run under there:
  `PGOPTIONS='-c statement_timeout=30s'` ends a query that waits on a lock
  for longer than that.
- `web`: serves the route table, each connection in a fiber of its own, and
  decodes a posted form. A path's query string is taken off before the route
  is matched, so `/notes?page=2` answers as `/notes` does, and `web/query req`
  reads it as a form: `web/value (web/query req) "page"` is "2". `web/input
  req` is what the request's body sent, read the same way whichever it was:
  a posted form, or the members of a JSON object when the request says
  `application/json`, each value as text. `web/request_header req name`
  reads a request's header by its lower-case name, "" when it has none. A
  request is
  read as bytes until its body is as long
  as its `Content-Length` says, since a browser often sends the head and the
  body in separate packets. A body over 10 MiB is refused with a 413 before it
  is read, and a client that sends `Expect: 100-continue`, as curl does before
  a large upload, is told to go on. A form sent as `multipart/form-data`, which is how a browser sends a
  file, reaches its action as any other form does: each file is written to
  `storage/` beside the app (or the directory `SENRO_STORAGE` names) under a
  key of 32 random hex digits, and the form holds the key where the file was,
  as Active Storage's disk service keeps a blob. The action stores the key in
  a column, and a view links it with `src=(blob_path e.photo)`, the file
  served at `/senro/blobs/<key>`. An image, a sound, a video or a PDF is shown
  in the page; any other kind is sent as a download, so an HTML file someone
  uploaded never runs as a page of the app. A request with a `Range` header
  for one span of the file, as an `<audio>` or `<video>` element sends when it
  seeks, is answered 206 with that span, and a span that starts past the end
  is answered 416 (`spec/serve/uploaded`). `SENRO_STORAGE=s3://<bucket>`
  keeps the files in an S3-compatible store such as Cloudflare R2 instead:
  `SENRO_S3_ENDPOINT` says where to ask it
  (`https://<account>.r2.cloudflarestorage.com`), `SENRO_S3_REGION` its region
  (`auto` when unset, as R2 takes it), and `AWS_ACCESS_KEY_ID` and
  `AWS_SECRET_ACCESS_KEY` the key. An upload is a PUT to a presigned URL,
  with the content type and disposition the store answers with, and
  `/senro/blobs/<key>` answers with a redirect to a URL that reads the file
  for five minutes, so the store sends the bytes and answers a `Range`
  itself (`spec/buckets/kept`). The URLs are signed by `objects`, with AWS's
  Signature Version 4; `spec/runs/presigned` pins the example AWS publishes.
  A file input left empty reads as "". The server opens a pool of database sessions when it
  starts (`sessions` in `web.kso`); each request borrows one and gives it back
  when it has answered, and a request that finds them all lent waits. A
  session whose request failed or answered 500 is asked `select 1` before it
  goes back, and one whose connection has gone, because Postgres restarted,
  is replaced by a new connection (`spec/serve/reconnected`). A GET that
  found its session gone is answered again on the new one, so its reader
  sees the page; any other request may have changed something first, and
  keeps the answer it had. A request
  whose change cannot be announced, on such a session, still gets its answer.
  An app that starts while Postgres is still starting, as one can when a
  reboot starts both or an upgrade restarts Postgres, waits for it: `app/run`
  tries the first connection again once a second while it is refused, for a
  minute, and says so once (`spec/started_early`).
  An action may hand on what a model or a library refused, as it got it.
  `web/denied` goes out as a 403, `web/absent` as a 404 and `web/invalid` as
  a 422 with its problems. A failure of the database, the file system or the
  object store goes out as a 500, with its reason on standard error, and the
  server keeps serving. So does a crash, such as a number shifted by more places
  than it has: the action's work ends there, the reason and the line it
  happened on go to standard error, and every other request carries on
  (`spec/serve/crashes`). An action that answers something other than a
  response, such as a page's text on its own, is a 500 too. A connection
  is closed once its request is answered, and also when its client hangs
  up first or never sends one, so a client that leaves costs the server
  nothing it keeps. The server
  writes a line on standard output for each
  request as it answers it: the method the request stands for, the path, the
  status and the milliseconds it took, as in `PATCH /entries/3 303 in 9ms`.
  The query string is left out, a signed token in the path is written
  `:token`, and an uploaded file's key `:key`, so the log never holds a link
  that would reset a password or open a file. A request that would change something (any method but
  GET and HEAD) is refused with a 403 when a browser says another site sent it:
  `Sec-Fetch-Site` anything but `same-origin` or `none`, or, from a browser too
  old for that header, an `Origin` other than the app's own. The session cookie
  is SameSite=Lax, so a browser should not carry it on such a request anyway;
  this is the check Rails' `protect_from_forgery` makes. A request with neither
  header comes from a program, and is let through. Every answer carries the
  headers Rails sends by default: `x-frame-options: SAMEORIGIN`, so another
  site cannot show a page in a frame; `x-content-type-options: nosniff`;
  `referrer-policy: strict-origin-when-cross-origin`;
  `x-permitted-cross-domain-policies: none`; and `x-xss-protection: 0`. An
  answer that sets one of them itself keeps its own (`spec/serve/guarded`).
  It serves files under the app's
  `public/`, answers `web/redirect`, and answers `web/json status value`,
  as Rails' `render json:` does, for a request that asks for JSON
  (`web/wants_json? req`): one whose path ends `.json`, matched as the path
  without it, or whose Accept header names `application/json`. It keeps a
  session in a signed cookie
  (`web/session` and `web/kept`). An answer that would set the session the
  request already carries sets none, so a page answered from a session read
  before a sign-out cannot put the sign-in back. A request that a proxy
  took over HTTPS, and says so in `X-Forwarded-Proto`, is answered with
  every cookie marked `Secure`, so a browser never sends the session back
  in the clear (`spec/serve/noticed`). The server stamps each
  request with the time
  it arrived, and a sign-in (`web/signed_in`) lasts `web/session_days`,
  fourteen, from the request that made it; after that the session reads without
  its viewer. The cookie lasts until the browser closes, and a session made
  `web/lasting` keeps it for those fourteen days instead, through every later
  write, as Devise's "remember me" does; the guestbook's sign-in form offers
  it. A session made `web/idle_after held 30` also ends after thirty minutes
  with no request, as Devise's timeoutable does: each answer to a signed-in
  request more than a second after the last one rewrites the cookie with the
  time it was seen, and a request that arrives past the window reads without
  its viewer (`spec/serve/idle`). `web/signed_out` forgets the sign-in and
  keeps the rest. An answer can
  leave a notice for the next page, as Rails' flash does:
  `web/redirect "/" "Thank you for signing."` sends the browser
  on with one, the page it lands on reads it with `web/notice req`, and the
  server forgets it once that page is answered. A notice has a cookie of its
  own, so forgetting one never sets the session. It serves the app's
  JavaScript from `javascript/` and `vendor/javascript/`, and its
  stylesheets from `stylesheets/` (JavaScript, above). It also serves
  senro's page script at `/senro.js`. A layout that loads it gets pages that
  update in place: a link followed or a form sent on the app's own origin is
  fetched, and the page the server answers is morphed into the live one, so the
  browser never reloads. A form whose `enctype` is `multipart/form-data` is
  sent that way, with its files; any other is sent urlencoded. Once the app's browser module has loaded, a page the
  app answers with `views/answer` arrives as data and is rendered in the
  browser. The script keeps the app's module and the runtime in the browser's
  Cache Storage, each under its modification time, which the server writes into
  `/senro.js`, so a returning visitor compiles them without asking for them.
  A list whose rows carry a `key` has only the rows that changed place moved
  (`kata/README.md`, The format).
  Every answer to the script names that version, with the modification time
  of `importmap.json` beside the two modules', and a page opened before a
  deploy that changed any of them loads itself again, once. A field the visitor is typing
  in keeps what they typed, unless it was in the form just sent. A form that
  POSTs a `_method` of `PATCH` or `DELETE` is routed as that method, as in
  Rails. When a request that isn't a GET finishes, the server notifies
  Postgres's `senro` channel, and every page holding `/senro/live` open fetches
  itself again, so one visitor's change shows on another's page. The server
  listens on that channel with one database session for all its pages, so a
  page costs it one connection and Postgres nothing. Every fifteen seconds
  each page is sent a comment line, and a page it cannot be written to is let
  go; that takes two such lines, so a closed tab is forgotten within half a
  minute whether or not anyone is writing.
- `passwords`: passwords kept as PBKDF2-SHA-256 digests under a salt from
  the operating system's secure source (`os/random_bytes`).
  `passwords/digested password` describes the stored text, which names its
  rounds, salt and digest; `passwords/matches? password kept` checks a
  password against it, comparing every byte. A sign-in for a name with no
  account checks against `passwords/stand_in`, which costs the same, so a
  refusal's timing does not say whether the name exists. The rounds are
  `SENRO_PASSWORD_ROUNDS`, or 100,000 when it is unset; the comment above
  `default_rounds` says why that is below OWASP's figure. The specs set 30.
  A password reset link carries a `tokens` token with the purpose "reset",
  bound to the digest the account keeps, so a new password retires it, and
  good for `passwords/reset_minutes`, fifteen.
- `passkeys`: the server's half of WebAuthn. `passkeys/challenge` makes the
  thirty-two random bytes a ceremony answers, base64url; the app keeps it in
  the visitor's session. `passkeys/registered want client attestation`
  checks what the browser sent after an authenticator made a credential and
  answers a `passkeys/credential`: its id, its public key's two coordinates
  and its signature count. `passkeys/asserted want credential client data
  signature` checks a sign-in and answers the new count. Each answers a
  `passkeys/refusal` with the reason when something is wrong. `want` is
  `passkeys/expecting challenge origin rp_id`. The checks are WebAuthn's:
  the client data's type, challenge and origin, the hash of the relying
  party's id, a user present and verified, an ES256 key on P-256, the
  signature (kanso's `std/p256`) over the authenticator data and the client
  data's hash, and a count that rises when the authenticator counts.
  Attestation is neither asked for nor checked. `spec/runs/passkeys` holds
  a registration and a sign-in made with a real key by
  `spec/runs/passkeys/cases.py`, and each with one thing wrong.
- `bots`: Cloudflare Turnstile, for a form a program could fill by the
  thousand. `bots/site_key` is the key from `TURNSTILE_SITE_KEY`, or "",
  for a widget written as `div.cf-turnstile` with `data-sitekey` and
  `data-owned-by="turnstile"`; senro's page script loads Cloudflare's
  script when a page has one and draws each widget, which puts a token in
  its form as `cf-turnstile-response`, and draws it again after the form
  is sent, since a token answers one check. `bots/verified req form`
  posts the token, the client's address and `TURNSTILE_SECRET_KEY` to
  Cloudflare's siteverify and answers whether it said success. Without a
  secret key every form passes, as in development and in an app's specs.
  `TURNSTILE_VERIFY`, as `host:port/path`, names another server to ask in
  the clear: `spec/serve/bot_checked` answers with a stand-in, and
  `spec/generate/turnstile.mjs` drives the generated app's forms in
  Chromium with Cloudflare stood in for.
- `cbor`: CBOR (RFC 8949) read, as much as WebAuthn writes: integers, byte
  strings as `cbor/octets`, text, arrays, maps, booleans and null.
  `cbor/decoded bytes` answers the one value the bytes hold, or none. Tags,
  floats, indefinite lengths, a key twice in one map and bytes left over
  are refused.
- `tokens`: signed tokens for links an app mails out, as Rails 8's
  `generates_token_for` makes them. `tokens/made purpose req id bound t
  minutes` names a record, an expiry, and an HMAC over both, the purpose and
  a value the record holds now. Nothing is stored: when the bound value
  changes, the tokens made over the old one stop working, and a token made
  for one purpose opens nothing else. The HMAC is made under the secret the
  request carries. `tokens/id_of` reads the record's id, and `tokens/valid?
  purpose req token bound t` checks the rest.
- `clock`: the calendar arithmetic senro needs. `clock/utc_minute t` writes
  a moment of the app's clock as UTC to the minute, "2026-11-10 02:31 UTC",
  which is how a table keeps a time as text, and `clock/civil days` is the
  date so many days after 1970-01-01, which mail's date header is written
  from (`spec/runs/clock`).
- `mail`: mail an app sends, such as a password reset. `mail/composed from
  to subject body` makes a plain-text message, and `mail/delivered m` sends
  it the way `SENRO_MAIL` names: to standard error when it is unset, as
  development wants; to a file of its own under a directory (`dir:<path>`);
  or over SMTP (`smtp://user:pass@host:587`, `smtps://` for TLS from the
  first byte). `smtp://` sends only after STARTTLS and refuses a server that
  does not offer it; `smtp+insecure://` is for a mail catcher on the
  developer's own machine. `mail/url_for path` is the link a mail carries:
  `SENRO_URL`, or `http://127.0.0.1:3000` when it is unset, then the path,
  and never the request's Host header. A header holding a line break, or an
  address with no `@`, is refused before anything is sent. A subject that is not
  ASCII travels as RFC 2047 encoded words, and a body that is not ASCII, or
  holds a line longer than SMTP allows, as base64.
  `mail/delivered_later db m` queues the message as a job on the `mail`
  queue instead, as Action Mailer's `deliver_later` does, and a worker
  running `mail/performers` sends it. A message `delivered` would refuse is
  refused before it is queued.
- `jobs`: work an app does after the request that asked for it, as Active
  Job does it on Solid Queue. Each job is a row of `senro_jobs`, which
  `jobs/prepared db` makes when it is missing, so a job outlives the process
  that queued it. `jobs/later db queue name args t` queues the job `name`
  with a map of strings, to run at `t` or after. `jobs/worker db queue
  performers` works a queue until the process ends: `performers` maps each
  name to a function of the session and the arguments. A worker claims a job
  with `for update skip locked`, so two workers never take the same one, and
  holds it for five minutes, after which a worker that died leaves it to
  another. A job that succeeds is deleted. One that hands on a failure,
  crashes, or answers `jobs/try_again why` with a reason of its own, waits
  attempts^4 + 2 seconds and runs again, and after five attempts it stays in the table
  with the reason. `jobs/worked` takes one step of that loop at a moment the
  caller names, which is how `spec/db/jobs` runs it. `jobs/beside connect
  queue performers served` runs a worker in a fiber beside `served`, such as
  `web/serve`, which is how the guestbook sends its mail. A table with no
  performers starts no worker.

  An app's own jobs go by convention. A module named `<name>_job` is the job
  `<name>`, and its `pub fn perform db args` does the work. An entry that
  writes `derive jobs/performers` is given `performers`, the table from each
  job's name to its `perform`, to hand to a worker on `jobs/default_queue`.
  `jobs/perform_later db name args` queues a job to run as soon as a worker
  is free, and `jobs/perform_at db name args t` at `t` or after. A `_job`
  module with no `perform` is refused, and so is a name written as a string
  that is no job's (`spec/db/performed`, `spec/errors/job_without_perform`,
  `spec/errors/perform_later_no_job`).
- `browser`: what an app's components and pages need in the browser.
  `browser.kso` beside the app's entry lists its browser components, the
  records kata wrote, with `browser/answer [planner/component]`, or with
  `browser/answer_pages` when the module renders the app's pages too (see
  `kata/README.md`). `sh browser/build.sh <app>` builds it for the browser
  into the app's `public/senro/`, beside the runtime for wasm32 that
  `kanso build --wasm` writes with it. A module that answers pages is marked there too, and the server
  then answers a page a browser opens, which it says in `Sec-Fetch-Dest`,
  as the layout with nothing in it and the page's bytes in `#senro-first`.
  The module draws the content once it has loaded, so the server never
  draws a page's content for a browser (kanso#2521). A request that is no
  browser's navigation, from curl or a spec's `visit`, still gets the page,
  and so do mail, the error pages and an app with no such module. So does a
  browser that crashed on the module: the script keeps a cookie while the
  module loads or runs, and a page opened with it still set is answered
  finished and leaves the module alone for an hour. A browser that cannot
  run the module, Safari before 18.2 or an iPhone in Lockdown Mode, fetches
  the finished page (`spec/browser/crashed.mjs`). Until the module has loaded, an element marked
  `data-while-loading` shows and one marked `data-when-loaded` is hidden;
  afterwards it is the other way round. senro shows nothing of its own
  while loading.
- `wire`: the bytes pages and component states travel in. A value kata
  cannot see into is written behind a one-byte tag, and a record whose shape
  it reads from a template is written as its fields in order, with no names.
  `spec/runs/wire` prints each kind of value as its bytes.
- `data`: what an action running in the browser reads from the server.
  `data/ask "stock/low" [3]` asks the provider the app named `stock/low`,
  `data/all [a b]` asks for several in one request, and `data/then a f`
  goes on with what came back:

  ```
  pub fn opened s
    asks = [(data/ask "stock/low" [3]) (data/ask "orders/recent" [2])]
    data/then (data/all asks) (xs -> put (put s "low" xs[1]) "recent" xs[2])
  ```

  With `derive data/providers` an action calls a provider as it calls any
  function. A provider is a function whose first two parameters are the
  viewer and a database session (`low viewer db n`); where the app calls it
  with two arguments fewer, as `stock/low 3`, the derivation writes that
  function into the provider's module, which asks the server, and writes
  `provided`, the table `web/providers` answers from. A provider no code
  calls that way is not reachable from a page, so a server action, which takes
  the state after the viewer and the session, stays closed. The entry imports
  each provider's module, as an app imports `./views` for kata. A provider
  may sit in a resource's module beside its actions; `routes/rest` gives it
  no route.

  The browser's entry writes `derive data/asking` in the place of
  `derive data/providers`. It writes the asking half alone and leaves the
  providers' own bodies out of the page, with the private functions only
  they use. So that entry needs nothing the bodies read through: no
  `derive models/tables` and no migrations (`examples/pantry/browser.kso`).

  An action that asks answers what it asks for instead of its next state.
  The page sends every call one round holds to `POST /senro/data` in one
  request, then runs the action again with the answers; the action is a
  function of its state and those answers alone, so it comes to the same
  question and goes on past it. A call that needs another's answer, inside
  `data/then`, waits a round; calls that need none share one. The server
  names its providers with `web/providers routes stock/provided`. A
  request says which page it comes from, and the server answers it as it
  would answer that page. The page's module must lean on a module that asks
  for each provider called: the module itself, or one its calls reach, as a
  page's action reaches the component whose action asks. The derivation
  works that out from the app's calls, so a page that does not use a
  provider cannot be named to reach it. Behind `web/requiring_sign_in`, a
  page that asks for a sign-in answers only a visitor who has one, and the
  module's `admits?` is asked once for the whole request (see below). So a
  provider checks nothing about the viewer that its page has checked. Its
  arguments are still the page's to choose, and what it reads for them goes
  through a model's policy as any read does (`spec/serve/admitted`,
  `spec/runs/provided`).
- `accounts`: what an account keeps beside its password, as Devise's
  lockable and trackable keep it. A sign-in hands `accounts/attempt` the
  account it found and the password typed, with its lockout (`locks_after`
  wrong passwords lock an account for `locked_minutes`), and answers the
  verdict: `signed`, `inactive` for an account the app holds back, such as
  one whose address is not confirmed, `locked`, or `wrong`. `attempt`
  counts a wrong password and locks the account on the last of a run,
  answering the lock's stamp for an unlock link; a right one ends the run,
  lifts a lock, and counts and stamps the sign-in, keeping the one before
  it. `accounts/columns` lists the columns it writes. The guestbook's
  sign-in is written with it (`examples/guestbook/session.kso`), and so is
  the one `generate authentication` writes (`spec/generate/drive.sh` drives
  it to a lock).
- `kata`: `.kata` templates, compiled to kanso functions while the app
  compiles; see `kata/README.md`.

## Specs

```
KANSO=/path/to/kanso sh spec.sh
```

`.kanso-version` pins the compiler CI builds. The comment at the top of
`spec.sh` lists what the specs check. `SENRO_NO_DB=1` skips those that need
Postgres, and `SPEC_WRITE=1` rewrites the goldens. The specs that run a
browser module as wasm want a kanso that writes its runtime for wasm32
beside what it builds, and are skipped without one unless
`SENRO_WASM=required`.

`bench/pages` is a page with a component on it, and `bench/pages.golden`
pins what it costs: the bytes its data takes on the wire, and the wasm
instructions the server and the browser module each execute for it.
`KANSO_COUNT` names kanso's `count_module`, which does the counting, and
the benchmark is skipped without it.
