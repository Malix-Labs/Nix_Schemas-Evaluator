{
  lib,
  evaluation,
  knownSystems ? lib.systems.doubles.all,
}:
/**
  Lazy Target-System Collector for CI Planners and Schedulers.

  Why this adapter uses `inventory` instead of `derivations`/`select`:
  Inspecting only `inventory` (`children` keys and `forSystems` on host
  configurations) avoids forcing underlying derivations or triggering Import From
  Derivation (IFD) for foreign architectures while discovering which target
  systems a flake defines.
*/
inventoryAdapter: resolvedFlake: allSchemas:
{
  # Optional list of attribute path lists (e.g. [ [ "nixosConfigurations" ] ]).
  paths ? null,
  # Safe mode forwarded to inventoryAdapter.
  safe ? true,
}:
let
  inherit (evaluation) buildPathTrie mkPathChecker;

  pathTrie = if paths != null then buildPathTrie paths else null;
  isPathRequested = mkPathChecker pathTrie;

  inv = inventoryAdapter resolvedFlake allSchemas { inherit safe; };

  hasContent =
    node:
    (node ? derivationAttrPath)
    || (node ? forSystems && lib.isList node.forSystems && node.forSystems != [ ])
    || (node ? children && lib.isAttrs node.children && node.children != { });

  hasRequestedMatch =
    currPath: node:
    let
      req = isPathRequested currPath;
    in
    if req == "none" || !(lib.isAttrs node) then
      false
    else if req == "all" then
      hasContent node
    else
      let
        children = if node ? children && lib.isAttrs node.children then node.children else { };
      in
      lib.any (n: hasRequestedMatch (currPath ++ [ n ]) children.${n}) (lib.attrNames children);

  collect =
    currPath: node:
    if isPathRequested currPath == "none" || !(lib.isAttrs node) then
      [ ]
    else
      let
        fromForSystems = if node ? forSystems && lib.isList node.forSystems then node.forSystems else [ ];
        children = if node ? children && lib.isAttrs node.children then node.children else { };
        childNames = lib.attrNames children;
        fromChildSystems = lib.filter (
          n: lib.elem n knownSystems && hasRequestedMatch (currPath ++ [ n ]) children.${n}
        ) childNames;
        fromChildren = lib.concatMap (
          n: if lib.elem n knownSystems then [ ] else collect (currPath ++ [ n ]) children.${n}
        ) childNames;
      in
      fromForSystems ++ fromChildSystems ++ fromChildren;
in
lib.sort builtins.lessThan (
  lib.unique (lib.concatMap (k: collect [ k ] inv.${k}) (lib.attrNames inv))
)
