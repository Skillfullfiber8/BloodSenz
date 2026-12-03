/// Clinical grouping for catalogued laboratory parameters.
enum ParameterCategory {
  cbc,
  glucose,
  lipid,
  liver,
  kidney,
  thyroid,
  iron,
  other,
}

/// Specification for one canonical blood-test parameter in [ParameterCatalog].
class CanonicalParameterSpec {
  const CanonicalParameterSpec({
    required this.id,
    required this.displayName,
    required this.category,
    required this.canonicalUnit,
    required this.acceptedLexicalUnits,
    required this.exactNormalizedAliases,
    this.minPlausibleCanonical,
    this.maxPlausibleCanonical,
  });

  final String id;
  final String displayName;
  final ParameterCategory category;
  final String canonicalUnit;
  final Set<String> acceptedLexicalUnits;
  final Set<String> exactNormalizedAliases;
  final double? minPlausibleCanonical;
  final double? maxPlausibleCanonical;
}

/// Result of attempting to match a raw report label against [ParameterCatalog].
class ParameterMatchResult {
  const ParameterMatchResult({
    this.spec,
    required this.cleanedOriginalName,
  });

  final CanonicalParameterSpec? spec;
  final String cleanedOriginalName;

  bool get isMatched => spec != null;
  String get displayName => spec?.displayName ?? cleanedOriginalName;
}

/// Versioned, conservative exact-alias catalog of common blood-test parameters.
///
/// Clinically distinct parameters (e.g., fasting vs random vs postprandial
/// glucose vs HbA1c; HDL vs LDL vs total cholesterol; percentage vs absolute
/// leukocyte counts; total vs direct vs indirect bilirubin; Urea vs BUN) have
/// separate canonical IDs and are never merged. Ambiguous labels without
/// qualifiers remain unmapped.
class ParameterCatalog {
  const ParameterCatalog();

  static const String catalogVersion = '1.0.0';

  static final List<CanonicalParameterSpec> specs = [
    // --- Complete Blood Count (CBC) ---
    CanonicalParameterSpec(
      id: 'cbc_hemoglobin',
      displayName: 'Hemoglobin',
      category: ParameterCategory.cbc,
      canonicalUnit: 'g/dL',
      acceptedLexicalUnits: {'g/dL', 'g/L'},
      exactNormalizedAliases: {
        'hemoglobin',
        'haemoglobin',
        'hb',
        'hgb',
        'hemoglobin hb',
        'haemoglobin hb',
        'hb hemoglobin',
        'haemoglobin hgb',
      },
      minPlausibleCanonical: 1.0,
      maxPlausibleCanonical: 30.0,
    ),
    CanonicalParameterSpec(
      id: 'cbc_hematocrit',
      displayName: 'Hematocrit',
      category: ParameterCategory.cbc,
      canonicalUnit: '%',
      acceptedLexicalUnits: {'%', 'L/L'},
      exactNormalizedAliases: {
        'hematocrit',
        'haematocrit',
        'hct',
        'pcv',
        'packed cell volume',
        'packed cell volume pcv',
        'hematocrit hct',
      },
      minPlausibleCanonical: 5.0,
      maxPlausibleCanonical: 85.0,
    ),
    CanonicalParameterSpec(
      id: 'cbc_rbc',
      displayName: 'Red Blood Cell Count',
      category: ParameterCategory.cbc,
      canonicalUnit: '10^6/uL',
      acceptedLexicalUnits: {'10^6/uL', '10^12/L'},
      exactNormalizedAliases: {
        'rbc',
        'rbc count',
        'red blood cell',
        'red blood cell count',
        'red blood cells',
        'total rbc',
        'total rbc count',
        'erythrocyte count',
      },
      minPlausibleCanonical: 0.5,
      maxPlausibleCanonical: 12.0,
    ),
    CanonicalParameterSpec(
      id: 'cbc_wbc_abs',
      displayName: 'White Blood Cell Count',
      category: ParameterCategory.cbc,
      canonicalUnit: '10^3/uL',
      acceptedLexicalUnits: {'10^3/uL', '10^9/L', 'cells/uL', 'cells/mm3'},
      exactNormalizedAliases: {
        'wbc',
        'wbc count',
        'total wbc',
        'total wbc count',
        'white blood cell',
        'white blood cell count',
        'white blood cells',
        'tlc',
        'total leukocyte count',
        'total leucocyte count',
        'leukocyte count',
        'leucocyte count',
      },
      minPlausibleCanonical: 0.1,
      maxPlausibleCanonical: 500.0,
    ),
    CanonicalParameterSpec(
      id: 'cbc_platelets',
      displayName: 'Platelet Count',
      category: ParameterCategory.cbc,
      canonicalUnit: '10^3/uL',
      acceptedLexicalUnits: {'10^3/uL', '10^9/L', 'cells/uL', 'cells/mm3'},
      exactNormalizedAliases: {
        'platelet',
        'platelets',
        'platelet count',
        'plt',
        'plt count',
        'thrombocyte count',
      },
      minPlausibleCanonical: 1.0,
      maxPlausibleCanonical: 2000.0,
    ),
    CanonicalParameterSpec(
      id: 'cbc_mcv',
      displayName: 'Mean Corpuscular Volume',
      category: ParameterCategory.cbc,
      canonicalUnit: 'fL',
      acceptedLexicalUnits: {'fL'},
      exactNormalizedAliases: {
        'mcv',
        'mean corpuscular volume',
        'mean corpuscular volume mcv',
      },
      minPlausibleCanonical: 30.0,
      maxPlausibleCanonical: 160.0,
    ),
    CanonicalParameterSpec(
      id: 'cbc_mch',
      displayName: 'Mean Corpuscular Hemoglobin',
      category: ParameterCategory.cbc,
      canonicalUnit: 'pg',
      acceptedLexicalUnits: {'pg'},
      exactNormalizedAliases: {
        'mch',
        'mean corpuscular hemoglobin',
        'mean corpuscular haemoglobin',
      },
      minPlausibleCanonical: 10.0,
      maxPlausibleCanonical: 60.0,
    ),
    CanonicalParameterSpec(
      id: 'cbc_mchc',
      displayName: 'Mean Corpuscular Hemoglobin Concentration',
      category: ParameterCategory.cbc,
      canonicalUnit: 'g/dL',
      acceptedLexicalUnits: {'g/dL', 'g/L'},
      exactNormalizedAliases: {
        'mchc',
        'mean corpuscular hemoglobin concentration',
        'mean corpuscular haemoglobin concentration',
      },
      minPlausibleCanonical: 15.0,
      maxPlausibleCanonical: 50.0,
    ),

    // --- Differential Leukocyte Counts (% vs Absolute strictly separated) ---
    CanonicalParameterSpec(
      id: 'cbc_neutrophils_pct',
      displayName: 'Neutrophils %',
      category: ParameterCategory.cbc,
      canonicalUnit: '%',
      acceptedLexicalUnits: {'%'},
      exactNormalizedAliases: {
        'neutrophils %',
        'neutrophil %',
        'neutrophils percent',
        'neutrophils percentage',
        'neutrophils pct',
        'segmented neutrophils %',
        'polymorphs %',
      },
      minPlausibleCanonical: 0.0,
      maxPlausibleCanonical: 100.0,
    ),
    CanonicalParameterSpec(
      id: 'cbc_neutrophils_abs',
      displayName: 'Absolute Neutrophil Count',
      category: ParameterCategory.cbc,
      canonicalUnit: '10^3/uL',
      acceptedLexicalUnits: {'10^3/uL', '10^9/L', 'cells/uL', 'cells/mm3'},
      exactNormalizedAliases: {
        'absolute neutrophil count',
        'absolute neutrophils',
        'neutrophils absolute',
        'neutrophil count absolute',
        'anc',
        'anc absolute neutrophil count',
      },
      minPlausibleCanonical: 0.0,
      maxPlausibleCanonical: 200.0,
    ),
    CanonicalParameterSpec(
      id: 'cbc_lymphocytes_pct',
      displayName: 'Lymphocytes %',
      category: ParameterCategory.cbc,
      canonicalUnit: '%',
      acceptedLexicalUnits: {'%'},
      exactNormalizedAliases: {
        'lymphocytes %',
        'lymphocyte %',
        'lymphocytes percent',
        'lymphocytes percentage',
        'lymphocytes pct',
      },
      minPlausibleCanonical: 0.0,
      maxPlausibleCanonical: 100.0,
    ),
    CanonicalParameterSpec(
      id: 'cbc_lymphocytes_abs',
      displayName: 'Absolute Lymphocyte Count',
      category: ParameterCategory.cbc,
      canonicalUnit: '10^3/uL',
      acceptedLexicalUnits: {'10^3/uL', '10^9/L', 'cells/uL', 'cells/mm3'},
      exactNormalizedAliases: {
        'absolute lymphocyte count',
        'absolute lymphocytes',
        'lymphocytes absolute',
        'lymphocyte count absolute',
        'alc',
      },
      minPlausibleCanonical: 0.0,
      maxPlausibleCanonical: 200.0,
    ),
    CanonicalParameterSpec(
      id: 'cbc_monocytes_pct',
      displayName: 'Monocytes %',
      category: ParameterCategory.cbc,
      canonicalUnit: '%',
      acceptedLexicalUnits: {'%'},
      exactNormalizedAliases: {
        'monocytes %',
        'monocyte %',
        'monocytes percent',
        'monocytes percentage',
      },
      minPlausibleCanonical: 0.0,
      maxPlausibleCanonical: 100.0,
    ),
    CanonicalParameterSpec(
      id: 'cbc_monocytes_abs',
      displayName: 'Absolute Monocyte Count',
      category: ParameterCategory.cbc,
      canonicalUnit: '10^3/uL',
      acceptedLexicalUnits: {'10^3/uL', '10^9/L', 'cells/uL', 'cells/mm3'},
      exactNormalizedAliases: {
        'absolute monocyte count',
        'absolute monocytes',
        'monocytes absolute',
        'amc',
      },
      minPlausibleCanonical: 0.0,
      maxPlausibleCanonical: 50.0,
    ),
    CanonicalParameterSpec(
      id: 'cbc_eosinophils_pct',
      displayName: 'Eosinophils %',
      category: ParameterCategory.cbc,
      canonicalUnit: '%',
      acceptedLexicalUnits: {'%'},
      exactNormalizedAliases: {
        'eosinophils %',
        'eosinophil %',
        'eosinophils percent',
        'eosinophils percentage',
      },
      minPlausibleCanonical: 0.0,
      maxPlausibleCanonical: 100.0,
    ),
    CanonicalParameterSpec(
      id: 'cbc_eosinophils_abs',
      displayName: 'Absolute Eosinophil Count',
      category: ParameterCategory.cbc,
      canonicalUnit: '10^3/uL',
      acceptedLexicalUnits: {'10^3/uL', '10^9/L', 'cells/uL', 'cells/mm3'},
      exactNormalizedAliases: {
        'absolute eosinophil count',
        'absolute eosinophils',
        'eosinophils absolute',
        'aec',
      },
      minPlausibleCanonical: 0.0,
      maxPlausibleCanonical: 50.0,
    ),
    CanonicalParameterSpec(
      id: 'cbc_basophils_pct',
      displayName: 'Basophils %',
      category: ParameterCategory.cbc,
      canonicalUnit: '%',
      acceptedLexicalUnits: {'%'},
      exactNormalizedAliases: {
        'basophils %',
        'basophil %',
        'basophils percent',
        'basophils percentage',
      },
      minPlausibleCanonical: 0.0,
      maxPlausibleCanonical: 100.0,
    ),
    CanonicalParameterSpec(
      id: 'cbc_basophils_abs',
      displayName: 'Absolute Basophil Count',
      category: ParameterCategory.cbc,
      canonicalUnit: '10^3/uL',
      acceptedLexicalUnits: {'10^3/uL', '10^9/L', 'cells/uL', 'cells/mm3'},
      exactNormalizedAliases: {
        'absolute basophil count',
        'absolute basophils',
        'basophils absolute',
        'abc',
      },
      minPlausibleCanonical: 0.0,
      maxPlausibleCanonical: 20.0,
    ),

    // --- Glucose & Glycemic Markers (kept strictly separate) ---
    CanonicalParameterSpec(
      id: 'glucose_fasting',
      displayName: 'Fasting Blood Glucose',
      category: ParameterCategory.glucose,
      canonicalUnit: 'mg/dL',
      acceptedLexicalUnits: {'mg/dL', 'mmol/L'},
      exactNormalizedAliases: {
        'fbs',
        'fasting blood glucose',
        'fasting blood sugar',
        'fasting plasma glucose',
        'glucose fasting',
        'blood glucose fasting',
        'plasma glucose fasting',
        'fpg',
      },
      minPlausibleCanonical: 10.0,
      maxPlausibleCanonical: 1500.0,
    ),
    CanonicalParameterSpec(
      id: 'glucose_random',
      displayName: 'Random Blood Glucose',
      category: ParameterCategory.glucose,
      canonicalUnit: 'mg/dL',
      acceptedLexicalUnits: {'mg/dL', 'mmol/L'},
      exactNormalizedAliases: {
        'rbs',
        'random blood glucose',
        'random blood sugar',
        'random plasma glucose',
        'glucose random',
        'blood glucose random',
        'plasma glucose random',
      },
      minPlausibleCanonical: 10.0,
      maxPlausibleCanonical: 1500.0,
    ),
    CanonicalParameterSpec(
      id: 'glucose_postprandial',
      displayName: 'Postprandial Blood Glucose',
      category: ParameterCategory.glucose,
      canonicalUnit: 'mg/dL',
      acceptedLexicalUnits: {'mg/dL', 'mmol/L'},
      exactNormalizedAliases: {
        'ppbs',
        'ppbg',
        'postprandial blood glucose',
        'postprandial blood sugar',
        'post prandial blood glucose',
        'post prandial blood sugar',
        'glucose postprandial',
        'glucose pp',
        'blood glucose pp',
      },
      minPlausibleCanonical: 10.0,
      maxPlausibleCanonical: 1500.0,
    ),
    CanonicalParameterSpec(
      id: 'hba1c',
      displayName: 'HbA1c',
      category: ParameterCategory.glucose,
      canonicalUnit: '%',
      acceptedLexicalUnits: {'%'},
      exactNormalizedAliases: {
        'hba1c',
        'hb a1c',
        'a1c',
        'glycated hemoglobin',
        'glycosylated hemoglobin',
        'glycated haemoglobin',
        'glycosylated haemoglobin',
      },
      minPlausibleCanonical: 2.0,
      maxPlausibleCanonical: 25.0,
    ),

    // --- Lipid Panel (kept strictly separate) ---
    CanonicalParameterSpec(
      id: 'lipid_total_cholesterol',
      displayName: 'Total Cholesterol',
      category: ParameterCategory.lipid,
      canonicalUnit: 'mg/dL',
      acceptedLexicalUnits: {'mg/dL', 'mmol/L'},
      exactNormalizedAliases: {
        'total cholesterol',
        'cholesterol total',
        'serum total cholesterol',
        'tc',
      },
      minPlausibleCanonical: 20.0,
      maxPlausibleCanonical: 1500.0,
    ),
    CanonicalParameterSpec(
      id: 'lipid_ldl',
      displayName: 'LDL Cholesterol',
      category: ParameterCategory.lipid,
      canonicalUnit: 'mg/dL',
      acceptedLexicalUnits: {'mg/dL', 'mmol/L'},
      exactNormalizedAliases: {
        'ldl',
        'ldl cholesterol',
        'ldl c',
        'cholesterol ldl',
        'low density lipoprotein',
        'low density lipoprotein cholesterol',
      },
      minPlausibleCanonical: 5.0,
      maxPlausibleCanonical: 1000.0,
    ),
    CanonicalParameterSpec(
      id: 'lipid_hdl',
      displayName: 'HDL Cholesterol',
      category: ParameterCategory.lipid,
      canonicalUnit: 'mg/dL',
      acceptedLexicalUnits: {'mg/dL', 'mmol/L'},
      exactNormalizedAliases: {
        'hdl',
        'hdl cholesterol',
        'hdl c',
        'cholesterol hdl',
        'high density lipoprotein',
        'high density lipoprotein cholesterol',
      },
      minPlausibleCanonical: 5.0,
      maxPlausibleCanonical: 300.0,
    ),
    CanonicalParameterSpec(
      id: 'lipid_vldl',
      displayName: 'VLDL Cholesterol',
      category: ParameterCategory.lipid,
      canonicalUnit: 'mg/dL',
      acceptedLexicalUnits: {'mg/dL', 'mmol/L'},
      exactNormalizedAliases: {
        'vldl',
        'vldl cholesterol',
        'vldl c',
        'cholesterol vldl',
      },
      minPlausibleCanonical: 1.0,
      maxPlausibleCanonical: 500.0,
    ),
    CanonicalParameterSpec(
      id: 'lipid_triglycerides',
      displayName: 'Triglycerides',
      category: ParameterCategory.lipid,
      canonicalUnit: 'mg/dL',
      acceptedLexicalUnits: {'mg/dL', 'mmol/L'},
      exactNormalizedAliases: {
        'triglycerides',
        'triglyceride',
        'tg',
        'serum triglycerides',
      },
      minPlausibleCanonical: 10.0,
      maxPlausibleCanonical: 5000.0,
    ),

    // --- Liver Panel ---
    CanonicalParameterSpec(
      id: 'liver_alt',
      displayName: 'ALT (SGPT)',
      category: ParameterCategory.liver,
      canonicalUnit: 'U/L',
      acceptedLexicalUnits: {'U/L'},
      exactNormalizedAliases: {
        'alt',
        'sgpt',
        'alt sgpt',
        'sgpt alt',
        'alanine aminotransferase',
        'alanine transaminase',
      },
      minPlausibleCanonical: 0.0,
      maxPlausibleCanonical: 10000.0,
    ),
    CanonicalParameterSpec(
      id: 'liver_ast',
      displayName: 'AST (SGOT)',
      category: ParameterCategory.liver,
      canonicalUnit: 'U/L',
      acceptedLexicalUnits: {'U/L'},
      exactNormalizedAliases: {
        'ast',
        'sgot',
        'ast sgot',
        'sgot ast',
        'aspartate aminotransferase',
        'aspartate transaminase',
      },
      minPlausibleCanonical: 0.0,
      maxPlausibleCanonical: 10000.0,
    ),
    CanonicalParameterSpec(
      id: 'liver_bilirubin_total',
      displayName: 'Total Bilirubin',
      category: ParameterCategory.liver,
      canonicalUnit: 'mg/dL',
      acceptedLexicalUnits: {'mg/dL', 'umol/L'},
      exactNormalizedAliases: {
        'total bilirubin',
        'bilirubin total',
        'serum total bilirubin',
      },
      minPlausibleCanonical: 0.0,
      maxPlausibleCanonical: 80.0,
    ),
    CanonicalParameterSpec(
      id: 'liver_bilirubin_direct',
      displayName: 'Direct Bilirubin',
      category: ParameterCategory.liver,
      canonicalUnit: 'mg/dL',
      acceptedLexicalUnits: {'mg/dL', 'umol/L'},
      exactNormalizedAliases: {
        'direct bilirubin',
        'bilirubin direct',
        'conjugated bilirubin',
      },
      minPlausibleCanonical: 0.0,
      maxPlausibleCanonical: 60.0,
    ),
    CanonicalParameterSpec(
      id: 'liver_bilirubin_indirect',
      displayName: 'Indirect Bilirubin',
      category: ParameterCategory.liver,
      canonicalUnit: 'mg/dL',
      acceptedLexicalUnits: {'mg/dL', 'umol/L'},
      exactNormalizedAliases: {
        'indirect bilirubin',
        'bilirubin indirect',
        'unconjugated bilirubin',
      },
      minPlausibleCanonical: 0.0,
      maxPlausibleCanonical: 60.0,
    ),

    // --- Kidney Panel ---
    CanonicalParameterSpec(
      id: 'kidney_creatinine',
      displayName: 'Serum Creatinine',
      category: ParameterCategory.kidney,
      canonicalUnit: 'mg/dL',
      acceptedLexicalUnits: {'mg/dL', 'umol/L'},
      exactNormalizedAliases: {
        'creatinine',
        'serum creatinine',
        's creatinine',
        'creatinine serum',
      },
      minPlausibleCanonical: 0.1,
      maxPlausibleCanonical: 30.0,
    ),
    CanonicalParameterSpec(
      id: 'kidney_urea',
      displayName: 'Serum Urea',
      category: ParameterCategory.kidney,
      canonicalUnit: 'mg/dL',
      acceptedLexicalUnits: {'mg/dL', 'mmol/L'},
      exactNormalizedAliases: {
        'urea',
        'serum urea',
        'blood urea',
      },
      minPlausibleCanonical: 1.0,
      maxPlausibleCanonical: 500.0,
    ),

    // --- Thyroid Panel ---
    CanonicalParameterSpec(
      id: 'thyroid_tsh',
      displayName: 'Thyroid Stimulating Hormone',
      category: ParameterCategory.thyroid,
      canonicalUnit: 'mIU/L',
      acceptedLexicalUnits: {'mIU/L', 'uIU/mL'},
      exactNormalizedAliases: {
        'tsh',
        'thyroid stimulating hormone',
        'thyroid stimulating hormone tsh',
        'serum tsh',
      },
      minPlausibleCanonical: 0.0,
      maxPlausibleCanonical: 500.0,
    ),
    CanonicalParameterSpec(
      id: 'thyroid_free_t4',
      displayName: 'Free T4',
      category: ParameterCategory.thyroid,
      canonicalUnit: 'ng/dL',
      acceptedLexicalUnits: {'ng/dL', 'pmol/L'},
      exactNormalizedAliases: {
        'free t4',
        'ft4',
        'free thyroxine',
      },
      minPlausibleCanonical: 0.05,
      maxPlausibleCanonical: 20.0,
    ),
    CanonicalParameterSpec(
      id: 'thyroid_total_t4',
      displayName: 'Total T4',
      category: ParameterCategory.thyroid,
      canonicalUnit: 'ug/dL',
      acceptedLexicalUnits: {'ug/dL'},
      exactNormalizedAliases: {
        'total t4',
        't4 total',
        'thyroxine total',
      },
      minPlausibleCanonical: 0.5,
      maxPlausibleCanonical: 40.0,
    ),

    // --- Iron Studies ---
    CanonicalParameterSpec(
      id: 'iron_ferritin',
      displayName: 'Ferritin',
      category: ParameterCategory.iron,
      canonicalUnit: 'ng/mL',
      acceptedLexicalUnits: {'ng/mL', 'ug/L'},
      exactNormalizedAliases: {
        'ferritin',
        'serum ferritin',
      },
      minPlausibleCanonical: 0.5,
      maxPlausibleCanonical: 10000.0,
    ),
    CanonicalParameterSpec(
      id: 'iron_serum',
      displayName: 'Serum Iron',
      category: ParameterCategory.iron,
      canonicalUnit: 'ug/dL',
      acceptedLexicalUnits: {'ug/dL', 'umol/L'},
      exactNormalizedAliases: {
        'serum iron',
        'iron serum',
      },
      minPlausibleCanonical: 1.0,
      maxPlausibleCanonical: 1000.0,
    ),
  ];

  static final Map<String, CanonicalParameterSpec> _aliasIndex =
      _buildAliasIndex();

  static final Map<String, CanonicalParameterSpec> _idIndex = {
    for (final spec in specs) spec.id: spec,
  };

  static Map<String, CanonicalParameterSpec> _buildAliasIndex() {
    final index = <String, CanonicalParameterSpec>{};
    for (final spec in specs) {
      for (final alias in spec.exactNormalizedAliases) {
        final key = normalizeLabelForLookup(alias);
        assert(
          !index.containsKey(key),
          'Duplicate alias "$key" in ParameterCatalog',
        );
        index[key] = spec;
      }
    }
    return index;
  }

  CanonicalParameterSpec? byId(String? id) =>
      id == null ? null : _idIndex[id];

  ParameterMatchResult matchName(String rawName) {
    final cleaned = rawName.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (cleaned.isEmpty) {
      return const ParameterMatchResult(cleanedOriginalName: 'Unknown test');
    }
    final lookupKey = normalizeLabelForLookup(cleaned);
    return ParameterMatchResult(
      spec: _aliasIndex[lookupKey],
      cleanedOriginalName: cleaned,
    );
  }

  /// Normalizes punctuation and whitespace conservatively while preserving `%`.
  static String normalizeLabelForLookup(String input) {
    return input
        .toLowerCase()
        .replaceAll('%', ' % ')
        .replaceAll(RegExp(r'[^a-z0-9%]+'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }
}
