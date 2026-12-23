import java.io.PrintStream;
import java.util.Arrays;

/** Writes what it was started with to a file, because a GUI launcher has no console. */
public class TestApp {
	public static void main(String[] args) throws Exception {
		try (PrintStream out = new PrintStream(System.getProperty("test.output"), "UTF-8")) {
			out.println("arch=" + System.getProperty("os.arch"));
			out.println("args=" + Arrays.toString(args));
			out.println("home=" + System.getProperty("java.home"));
			out.println("extra=" + (TestApp.class.getResource("/extra.txt") != null));
		}
		System.out.println("Hello from Java");
		System.exit(7);
	}
}
