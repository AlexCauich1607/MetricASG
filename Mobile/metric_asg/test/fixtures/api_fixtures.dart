const Map<String, dynamic> fixtureEvaluationStructureJson = {
  'methodology_id': 1,
  'methodology_version': '1.0.0',
  'ambits': [
    {
      'id': 1,
      'name': 'Ambiental',
      'letter': 'A',
      'color': '#37AB48',
      'components': [
        {
          'id': 10,
          'ambit_id': 1,
          'name': 'Gestión energética',
          'description': 'Consumo y eficiencia',
          'display_order': 1,
        },
      ],
      'indicators': [
        {
          'id': 101,
          'title': 'Medición eléctrica',
          'question': '¿La empresa mide su consumo eléctrico mensual?',
          'component_id': 10,
          'answers': [
            {
              'id': 1001,
              'maturity_level_id': 1,
              'maturity_name': 'Básico',
              'value': 6,
              'text': 'No se mide regularmente',
            },
            {
              'id': 1002,
              'maturity_level_id': 3,
              'maturity_name': 'Avanzado',
              'value': 10,
              'text': 'Se mide y audita mensualmente',
            },
          ],
        },
      ],
    },
    {
      'id': 2,
      'name': 'Social',
      'letter': 'S',
      'color': '#1565C0',
      'components': [],
      'indicators': [
        {
          'id': 102,
          'title': 'Seguridad laboral',
          'question': '¿Cuenta con protocolo de seguridad e higiene?',
          'component_id': null,
          'answers': [
            {
              'id': 1003,
              'maturity_level_id': 2,
              'maturity_name': 'Intermedio',
              'value': 8,
              'text': 'Protocolo documentado',
            },
          ],
        },
      ],
    },
  ],
};

const Map<String, dynamic> fixtureLatestResultsJson = {
  'evaluation_id': 42,
  'methodology_id': 1,
  'methodology_version': '1.0.0',
  'date': '2026-11-20',
  'global_score': 8.9,
  'global_maturity_level': 'Intermedio',
  'global_maturity_color': '#13b46e',
  'ambits': [
    {
      'ambit_id': 1,
      'ambit_name': 'Ambiental',
      'score': 9.8,
      'letter': 'A',
      'color': '#37AB48',
      'maturity_level': 'Avanzado',
      'maturity_color': '#0a4057',
      'feedback': 'Mantener auditorías energéticas trimestrales.',
      'components': [
        {
          'component_id': 10,
          'name': 'Gestión energética',
          'description': 'Consumo y eficiencia',
          'display_order': 1,
          'score': 9.8,
          'indicator_count': 1,
          'answered_count': 1,
          'indicators': [],
        },
      ],
      'unassigned_indicators': [],
    },
    {
      'ambit_id': 2,
      'ambit_name': 'Social',
      'score': 8.6,
      'letter': 'S',
      'color': '#1565C0',
      'maturity_level': 'Intermedio',
      'maturity_color': '#13b46e',
      'feedback': 'Ampliar capacitación anual.',
      'components': [],
      'unassigned_indicators': [],
    },
    {
      'ambit_id': 3,
      'ambit_name': 'Gobernanza',
      'score': 8.3,
      'letter': 'G',
      'color': '#4527A0',
      'maturity_level': 'Intermedio',
      'maturity_color': '#13b46e',
      'feedback': 'Formalizar comité de ética.',
      'components': [],
      'unassigned_indicators': [],
    },
  ],
};

const Map<String, dynamic> fixtureImprovementActionJson = {
  'id': 7,
  'evaluation_id': 42,
  'indicator_id': 101,
  'ai_recommendation_id': null,
  'title': 'Implementar tablero de consumo eléctrico',
  'gap_description': 'Falta de registro automatizado',
  'description': 'Instalar medidores inteligentes por área.',
  'priority': 'HIGH',
  'responsible': 'Responsable de Planta',
  'target_date': '2027-02-15',
  'status': 'IN_PROGRESS',
  'created_at': '2026-11-25T10:00:00Z',
  'updated_at': '2026-11-26T12:00:00Z',
};

const Map<String, dynamic> fixtureImprovementProgressJson = {
  'evaluation_id': 42,
  'total': 4,
  'pending': 1,
  'in_progress': 2,
  'completed': 1,
  'cancelled': 0,
  'progress_percentage': 25.0,
};
