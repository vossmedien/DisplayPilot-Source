import { createRoot } from "react-dom/client";
import HubAccess from "./components/HubAccess";

const rootElement = document.getElementById("displaypilot-hub-root");
if (!rootElement) throw new Error("DisplayPilot Hub root element is missing");

createRoot(rootElement).render(<HubAccess />);
