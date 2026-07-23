// Resolve WPF / WinForms namespace ambiguities caused by ImplicitUsings + UseWPF + UseWindowsForms
global using Application = System.Windows.Application;
global using Brushes = System.Windows.Media.Brushes;
global using Button = System.Windows.Controls.Button;
global using Color = System.Windows.Media.Color;
global using TextBox = System.Windows.Controls.TextBox;
global using Point = System.Drawing.Point;
global using HorizontalAlignment = System.Windows.HorizontalAlignment;
global using VerticalAlignment = System.Windows.VerticalAlignment;
global using Clipboard = System.Windows.Forms.Clipboard;
global using FontFamily = System.Windows.Media.FontFamily;
global using FontWeight = System.Windows.FontWeight;
global using FontWeights = System.Windows.FontWeights;
global using Orientation = System.Windows.Controls.Orientation;
