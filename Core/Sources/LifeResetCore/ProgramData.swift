import Foundation

/// One lesson of the study programme. Topics come from the official NIE syllabus documents
/// (Combined Mathematics, and Physics implemented from 2017). ICT has no topics until a syllabus is added.
public struct ProgramLesson: Equatable, Sendable {
    public var name: String
    public var hours: Double
    /// Practice and past-paper lessons need to be completed, not mastered.
    public var isPractice: Bool
    public var topics: [String]

    public init(_ name: String, _ hours: Double, practice: Bool = false, topics: [String] = []) {
        self.name = name
        self.hours = hours
        self.isPractice = practice
        self.topics = topics
    }
}

public struct ProgramStage: Equatable, Sendable {
    public var subject: String
    public var isFinalRevision: Bool
    /// Target length in days from the start, or 0 for none.
    public var targetDays: Int
    public var lessons: [ProgramLesson]

    public var hours: Double { lessons.reduce(0) { $0 + $1.hours } }
}

public enum StudyProgram {
    public static let finalRevisionName = "Final Revision"

    /// Your 5,000-hour budget, in the order the stages must be done.
    public static let stages: [ProgramStage] = [
        ProgramStage(subject: "Combined Mathematics", isFinalRevision: false, targetDays: 90, lessons: [
            ProgramLesson("Functions, equations, inequalities and polynomials", 55, topics: [
                "Real numbers (1.1–1.2)", "Functions (2.1–2.2)", "Quadratic functions and quadratic equations (3.1–3.2)",
                "Polynomials (4.1–4.3)", "Rational functions (5.1)",
                "Basic properties of inequalities and solutions of inequalities (7.1–7.3)"
            ]),
            ProgramLesson("Indices, logarithms and trigonometry", 45, topics: [
                "Index laws and logarithmic laws (6.1)", "Angular measurements (8.1–8.2)", "Circular functions (9.1–9.4)",
                "Solving trigonometric equations (9.5)", "Trigonometric identities (10.1–10.4)",
                "Sine rule, cosine rule (11.1–11.2)", "Inverse trigonometric functions (12.1–12.3)"
            ]),
            ProgramLesson("Limits, differentiation and applications", 75, topics: [
                "Limits (13.1–13.8)", "Derivatives (14.1–14.8)", "Applications of derivatives (15.1–15.4)"
            ]),
            ProgramLesson("Integration and applications", 65, topics: ["Integration (16.1–16.9)"]),
            ProgramLesson("Coordinate geometry, straight lines and circles", 45, topics: [
                "Rectangular Cartesian system (17.1–17.2)", "Straight line (18.1–18.5)", "Circle (26.1, 27.1–27.5)"
            ]),
            ProgramLesson("Mathematical induction, series and binomial expansion", 45, topics: [
                "Principle of mathematical induction (19.1)", "Series (20.1–20.2, 21.1–21.2)", "Binomial expansion (22.1–22.3)"
            ]),
            ProgramLesson("Complex numbers", 35, topics: ["Complex numbers (23.1–23.7)"]),
            ProgramLesson("Permutations, combinations and probability", 45, topics: [
                "Permutations and combinations (24.1–24.5)", "Probability (Combined Mathematics II 4.1–4.5)"
            ]),
            ProgramLesson("Matrices and vectors", 45, topics: [
                "Matrices (25.1–25.4)", "Vectors (Combined Mathematics II 1.1–1.4)"
            ]),
            ProgramLesson("Statics and dynamics", 65, topics: [
                "Systems of coplanar forces acting at a point", "System of coplanar forces acting on a rigid body",
                "Equilibrium of three coplanar forces", "Friction", "Jointed rods", "Frameworks", "Centre of mass",
                "Motion in a straight line", "Projectiles", "Newton's laws of motion", "Work, power, energy",
                "Impulse and collision", "Relative motion", "Circular motion", "Simple harmonic motion"
            ]),
            ProgramLesson("Statistics", 30, topics: ["Statistics (Combined Mathematics II 5.1–5.9)"]),
            ProgramLesson("Topic-based question practice", 55, practice: true),
            ProgramLesson("Past papers, timed practice and error correction", 45, practice: true)
        ]),
        ProgramStage(subject: "Physics", isFinalRevision: false, targetDays: 0, lessons: [
            ProgramLesson("Measurement", 45, topics: [
                "1.1 Introduction to physics", "1.2 Physical quantities and units", "1.3 Dimensions",
                "1.4 Measuring instruments", "1.5 Scalars and vectors"
            ]),
            ProgramLesson("Mechanics", 180, topics: [
                "2.1 Kinematics", "2.2 Resultant of forces", "2.3 Force and motion", "2.4 Equilibrium",
                "2.5 Work, energy and power", "2.6 Rotational motion", "2.8 Fluid dynamics"
            ]),
            ProgramLesson("Oscillations and Waves", 130, topics: [
                "3.1 Oscillations", "3.2 Mechanical waves", "3.3 Properties of waves", "3.4 Stationary waves in strings",
                "3.5 Waves in gases", "3.6 Doppler effect", "3.7 Nature of sound", "3.8 Electromagnetic waves",
                "3.9 Geometrical optics", "3.10 Human eye", "3.11 Optical instruments"
            ]),
            ProgramLesson("Thermal Physics", 100, topics: [
                "4.1 Temperature", "4.2 Thermal expansion", "4.3 Gas laws", "4.4 Kinetic theory of gases",
                "4.5 Heat exchange", "4.6 Change of state", "4.7 Vapour and humidity", "4.8 Thermodynamics",
                "4.9 Transfer of heat"
            ]),
            ProgramLesson("Gravitational Field", 70, topics: ["5.1 Gravitational force field", "5.2 Earth's gravitational field"]),
            ProgramLesson("Electrostatic Field", 100, topics: [
                "6.1 Electrostatic force", "6.2 Flux model", "6.3 Electric potential", "6.4 Electric capacitance"
            ]),
            ProgramLesson("Magnetic Field", 100, topics: [
                "7.1 Magnetic force", "7.2 Magnetic force field", "7.3 Torque acting on a current loop"
            ]),
            ProgramLesson("Current Electricity", 110, topics: [
                "8.1 Fundamental concepts", "8.2 Energy and power", "8.3 Electromotive force", "8.4 Electric circuits",
                "8.5 Electrical measuring instruments", "8.6 Wheatstone bridge", "8.7 Potentiometer",
                "8.8 Electromagnetic induction"
            ]),
            ProgramLesson("Electronics", 90, topics: [
                "9.1 Semiconductors", "9.2 Transistor", "9.3 Operational amplifier", "9.4 Digital electronics"
            ]),
            ProgramLesson("Mechanical Properties of Matter", 75, topics: [
                "10.1 Elasticity of solids", "10.2 Viscosity", "10.3 Surface tension"
            ]),
            ProgramLesson("Matter and Radiation", 80, topics: [
                "11.1 Quantum nature of radiation", "11.2 Photoelectric effect", "11.3 Wave nature of matter",
                "11.4 X-rays", "11.5 Radioactivity", "11.6 Atomic nucleus"
            ]),
            ProgramLesson("Topic-based question practice", 90, practice: true),
            ProgramLesson("Past papers and error correction", 80, practice: true)
        ]),
        ProgramStage(subject: "ICT", isFinalRevision: false, targetDays: 0, lessons: [
            ProgramLesson("Concept of ICT", 25),
            ProgramLesson("Introduction to Computers", 45),
            ProgramLesson("Data Representation", 55),
            ProgramLesson("Fundamentals of Digital Circuits", 65),
            ProgramLesson("Computer Operating Systems", 45),
            ProgramLesson("Data Communication and Networking", 75),
            ProgramLesson("System Analysis and Design", 65),
            ProgramLesson("Database Management", 80),
            ProgramLesson("Programming", 110),
            ProgramLesson("Web Development", 75),
            ProgramLesson("Internet of Things", 45),
            ProgramLesson("ICT in Business", 45),
            ProgramLesson("New Trends and Future Directions", 35),
            ProgramLesson("ICT Project", 55, practice: true),
            ProgramLesson("Topic-based question practice", 45, practice: true),
            ProgramLesson("Past papers and error correction", 35, practice: true)
        ]),
        ProgramStage(subject: finalRevisionName, isFinalRevision: true, targetDays: 0, lessons: [
            ProgramLesson("Combined Mathematics revision", 650, practice: true),
            ProgramLesson("Physics revision", 550, practice: true),
            ProgramLesson("ICT revision", 400, practice: true),
            ProgramLesson("Full timed past papers", 350, practice: true),
            ProgramLesson("Mock examinations and performance analysis", 150, practice: true),
            ProgramLesson("Weak-topic revision and final preparation", 100, practice: true)
        ])
    ]

    public static var totalHours: Double { stages.reduce(0) { $0 + $1.hours } }
}
