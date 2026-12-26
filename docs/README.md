# Documentation

To install and run the project, start with the [root README](../README.md). The API reference is the Swagger UI at `/api-docs`.

| Document | Kind | Read it to |
|---|---|---|
| [CONTRIBUTING.md](CONTRIBUTING.md) | How-to | add an endpoint, write its specs, change the schema, open a PR |
| [operations.md](operations.md) | How-to and reference | configure, run and monitor the services |
| [architecture.md](architecture.md) | Explanation | see the layers, authentication and authorization, and why they work this way |
| [domains.md](domains.md) | Explanation | find a feature, and learn the rules for orders, payments and stock |
| [stock-service.md](stock-service.md) | Design, not built | see how orders and stock could be split, and why they are not |
| [roadmap.md](roadmap.md) | Plan | see what is missing and what comes next |
| [known-issues.md](known-issues.md) | Log | see open bugs, and what a `KI-xxx` in the code or a commit means |

## Keeping the docs useful

The structure follows [Diátaxis](https://diataxis.fr/): one kind of document per need. The upkeep follows Google's [documentation best practices](https://google.github.io/styleguide/docguide/best_practices.html): a few correct documents rather than many stale ones.

1. **Change the docs in the same PR as the code.**
2. **Write only what the code cannot say:** reasons, rules that span several files, risks. Columns are in [schema.rb](../db/schema.rb), endpoints in Swagger, routes in [routes.rb](../config/routes.rb).
3. **One fact, one place.** Link to it from elsewhere.
4. **No numbers that drift,** such as test counts, coverage or line numbers. Name the method or the file.
5. **Delete what is no longer true or needed.** Git keeps the old text.
