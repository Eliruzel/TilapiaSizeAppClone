function createTilapiaSizeSurvey() {
  const ratingColumns = ['5 – Strongly agree', '4 – Agree', '3 – Neutral', '2 – Disagree', '1 – Strongly disagree'];
  const properties = PropertiesService.getUserProperties();
  const existing = properties.getProperty('tilapiaSurveyId');
  const boundForm = FormApp.getActiveForm();
  if (boundForm || existing) {
    const form = boundForm || FormApp.openById(existing);
    const grids = form.getItems(FormApp.ItemType.GRID).filter(item => {
      const columns = item.asGridItem().getColumns();
      return /^[A-G]\.\s/.test(item.getTitle()) ||
        (columns.length >= 5 && columns.slice(0, 5).every((label, index) =>
          label.trim().startsWith(String(5 - index))));
    });
    if (grids.length) {
      for (const item of grids) item.asGridItem().setColumns(ratingColumns).setRequired(false);
      const pages = form.getItems(FormApp.ItemType.PAGE_BREAK);
      const section = pages.filter(item => item.getIndex() < grids[0].getIndex()).pop();
      if (section) section.asPageBreakItem().setHelpText(surveyRatingGuide());
      else grids[0].asGridItem().setHelpText(surveyRatingGuide());
      console.log('Updated ' + grids.length + ' rating grids: ' + form.getEditUrl());
      return;
    }
    if (form.getItems().length) throw new Error('No matching survey grids were found in ' + form.getEditUrl());
  }
  const form = boundForm || (existing ? FormApp.openById(existing) : FormApp.create('TilapiaSize: Automated Fish Size Grading for Aquaculture Using Mobile Vision', false));
  form.setTitle('TilapiaSize: Automated Fish Size Grading for Aquaculture Using Mobile Vision');
  form.setDescription('Dear Respondents,\n\nThis survey is part of our capstone project evaluating TilapiaSize, a web and mobile application for measuring and grading tilapia from images. We respectfully ask you to answer the questionnaire based on your experience using the system. Your responses will be kept confidential and used solely for academic and research purposes.');
  form.setCollectEmail(false).setProgressBar(true);
  form.addSectionHeaderItem().setTitle('Part I. Respondent Profile');
  form.addMultipleChoiceItem().setTitle('What is your role?')
    .setChoiceValues(['Fish Farmer', 'Fish Vendor', 'Consumer']).showOtherOption(true).setRequired(true);
  for (const title of ['Name', 'Age', 'Gender']) form.addTextItem().setTitle(title + ' (optional)');
  form.addTextItem().setTitle('Email (optional)').setValidation(FormApp.createTextValidation().requireTextIsEmail().build());
  form.addMultipleChoiceItem().setTitle('Which platform did you use?').setChoiceValues(['Web only', 'Mobile only', 'Both']).setRequired(true);
  form.addPageBreakItem().setTitle('Part II. System Evaluation')
    .setHelpText(surveyRatingGuide());
  const groups = [
  [
    "A. Functional Suitability",
    [
      "1. I could upload a fish photo for inspection.",
      "2. I could use the mobile camera to inspect a tilapia.",
      "3. The result showed both length and width in centimeters.",
      "4. I could see the size grade assigned to a fish.",
      "5. I could save an inspection result to the batch I selected."
    ]
  ],
  [
    "B. Performance Efficiency",
    [
      "1. The photo preview appeared promptly after I selected an image.",
      "2. The wait for a measurement was acceptable during my inspection.",
      "3. The live preview kept up as I moved the camera.",
      "4. My saved batch opened quickly enough for me to review its contents.",
      "5. I could switch between the dashboard and history without a disruptive delay."
    ]
  ],
  [
    "C. Usability",
    [
      "1. I understood how to position the camera above the fish.",
      "2. I could start an inspection without assistance.",
      "3. I could distinguish the length estimate from the width estimate.",
      "4. I could tell whether an inspection result had been saved.",
      "5. I could find a previous inspection in its batch."
    ]
  ],
  [
    "D. Reliability",
    [
      "1. My inspection finished without the app closing unexpectedly.",
      "2. My saved result was still available when I reopened its batch.",
      "3. Repeated inspections of the same photo gave consistent measurements.",
      "4. Live detection continued after the system saved a fish.",
      "5. When an inspection failed, I could try another photo."
    ]
  ],
  [
    "E. Security",
    [
      "1. The system asked me to sign in before I could view my saved batches.",
      "2. I could identify which account I was using.",
      "3. The batches I saw belonged to the account I signed in with.",
      "4. I could locate the option to change my password.",
      "5. After signing out, I had to sign in again to reopen my private batch records."
    ]
  ],
  [
    "F. Accuracy of the System",
    [
      "1. The system identified the tilapia visible in my photo.",
      "2. When I tested a scene without tilapia, the system avoided reporting a fish.",
      "3. The length estimate was close to my ruler measurement of the same fish.",
      "4. The width estimate was close to my ruler measurement across the widest part of the fish’s body.",
      "5. The size grade matched the grade expected from my ruler measurement using the same grading ranges."
    ]
  ],
  [
    "G. Overall Effectiveness",
    [
      "1. The results helped me decide how to group tilapia by size.",
      "2. I could compare the sizes of fish within a batch.",
      "3. Using the system reduced the time I spent recording fish sizes.",
      "4. Saved batches helped me review my grading work afterward.",
      "5. I would use TilapiaSize in a future grading session."
    ]
  ]
];
  for (const [title, rows] of groups) {
    form.addGridItem().setTitle(title).setRows(rows)
      .setColumns(ratingColumns).setRequired(false);
  }
  form.addPageBreakItem().setTitle('Part III. Comments and Suggestions');
  form.addParagraphTextItem().setTitle('What worked well? What would you improve about capturing a fish, reading its measurements, or reviewing a batch?');
  form.setConfirmationMessage('Thank you for your time and participation.');
  properties.setProperty('tilapiaSurveyId', form.getId());
  console.log('Edit your survey: ' + form.getEditUrl());
}

function surveyRatingGuide() {
  return [
    'Direction: Please read each statement carefully and indicate your level of agreement by checking (✔) the appropriate box that best represents your assessment.',
    '',
    'SCALE  |  PARAMETER  |  VERBAL INTERPRETATION',
    '5  |  4.20–5.00  |  Strongly Agree (SA)',
    '4  |  3.40–4.19  |  Agree (A)',
    '3  |  2.60–3.39  |  Neutral (N)',
    '2  |  1.80–2.59  |  Disagree (D)',
    '1  |  1.00–1.79  |  Strongly Disagree (SD)',
    '',
    'Leave a statement blank if you did not use the feature or cannot assess it.'
  ].join('\n');
}
