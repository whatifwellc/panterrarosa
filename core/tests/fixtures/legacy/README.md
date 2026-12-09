# Legacy trainer files (test fixtures)

Two tests read 1997–98 files made with old Windows trainers (format in `docs/FORMAT.md` Appendix F). They belong to
their original authors and are **not stored in this repository**. To run those tests, download them:

```sh
core/scripts/fetch_legacy_fixtures.sh
```

The script downloads three zips from the guardiansofjustice.com Diablo item archive (`legititem.zip` and `kingaxe.zip`,
73 items published as legit, and `cc.zip`, a character collection), and unpacks only the `.ITM`/`.CHA` data files into
this folder. The executables in those zips are never extracted. Without the files, the two tests are skipped.
