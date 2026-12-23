    var langs = {{ site.data.languages | map: "code" | jsonify }}, slugs = {{ site.data.languages | map: "slug" | jsonify }};
    function pick(tag) {
      tag = String(tag || '').toLowerCase().replace('_', '-');
      var p = tag.split('-'), base = p[0], region = p[1] || '';
      var alias = {
        'zh-cn': 'zh-Hans', 'zh-sg': 'zh-Hans', 'zh-my': 'zh-Hans', 'zh-tw': 'zh-Hant', 'zh-hk': 'zh-HK', 'zh-mo': 'zh-HK',
        'pt-pt': 'pt-PT', 'pt-ao': 'pt-PT', 'pt-mz': 'pt-PT', 'fr-ca': 'fr-CA', 'es-es': 'es',
        'nb': 'no', 'nn': 'no', 'iw': 'he', 'in': 'id'
      };
      var want = alias[tag] || alias[base];
      if (!want) {
        if (base === 'zh') want = /-(hk|mo)\b/.test(tag) ? 'zh-HK' : /hant/.test(tag) ? 'zh-Hant' : 'zh-Hans';
        else if (base === 'pt') want = 'pt-BR';
        else if (base === 'es') want = region && region !== 'es' ? 'es-419' : 'es';
        else want = base;
      }
      return langs.indexOf(want) >= 0 ? want : null;
    }
    // The language chosen from the menu, else the first of the browser's that the site has.
    function saved() { try { var s = localStorage.getItem('lang'); return langs.indexOf(s) >= 0 ? s : null; } catch (e) { return null; } }
    function preferred() {
      var prefs = navigator.languages && navigator.languages.length ? navigator.languages : [navigator.language];
      for (var i = 0; i < prefs.length; i++) { var c = pick(prefs[i]); if (c) return c; }
      return null;
    }
